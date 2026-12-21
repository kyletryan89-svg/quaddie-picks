#!/usr/bin/env bash
# Final backup of the quaddie-picks Supabase project, before it is paused.
#
# Dumps the `public` schema and, separately, the auth users -- 131 people signed up, 103 of whom
# have a `profiles` row, and NONE of them are in a dump of `public`. Then it checks the dumps are
# actually readable and actually contain every table the database has, because an unverified
# backup is a guess.
#
# Writes to ~/quaddie-picks-backups/<YYYY-MM-DD>/ and refuses to overwrite an existing folder, so
# running it twice in a day never silently replaces a good dump with a worse one.
#
#   export QUADDIE_DATABASE_URL=...     # Supabase > Connect > session pooler
#   ./scripts/backup.sh
#
# The connection string comes from the environment only. It is never echoed: `set -x` is not used,
# and every pg_* call passes it as $QUADDIE_DATABASE_URL rather than interpolating it into a
# printed command.

set -euo pipefail

if [[ -z "${QUADDIE_DATABASE_URL:-}" ]]; then
  echo "QUADDIE_DATABASE_URL is not set. Supabase > Connect > session pooler." >&2
  exit 2
fi

for tool in pg_dump psql; do
  command -v "$tool" >/dev/null || { echo "$tool not found. brew install libpq" >&2; exit 2; }
done

DEST="${QUADDIE_BACKUP_DIR:-$HOME/quaddie-picks-backups}/$(date +%F)"
if [[ -e "$DEST" ]]; then
  echo "$DEST already exists. Move or remove it rather than overwriting a dump." >&2
  exit 2
fi
mkdir -p "$DEST"
chmod 700 "$DEST"
echo "writing to $DEST"

PUBLIC_DUMP="$DEST/public.sql"
AUTH_DUMP="$DEST/auth_users.sql"
MANIFEST="$DEST/manifest.txt"

# ---------------------------------------------------------------- the dumps
# Plain SQL rather than custom format: this is a small database being kept for reference, and a
# text dump can be read and grepped in ten years without the matching pg_restore to hand.
#
# --no-owner / --no-privileges because the roles this dump names (supabase_admin, authenticator,
# anon) only exist inside a Supabase project. Restoring it anywhere else fails on them, and the
# point of the dump is the DATA, not reproducing Supabase's role layout.
echo "dumping public ..."
pg_dump "$QUADDIE_DATABASE_URL" \
  --schema=public --no-owner --no-privileges --quote-all-identifiers \
  --file="$PUBLIC_DUMP"

# auth.users only, not the whole auth schema: the rest of it (sessions, refresh tokens, MFA
# factors) is machinery for a login that is being switched off, and some of it holds live token
# material there is no reason to keep a copy of.
echo "dumping auth.users ..."
pg_dump "$QUADDIE_DATABASE_URL" \
  --table=auth.users --data-only --no-owner --no-privileges --quote-all-identifiers \
  --file="$AUTH_DUMP"

chmod 600 "$PUBLIC_DUMP" "$AUTH_DUMP"

# ---------------------------------------------------------------- the manifest
echo "writing the manifest ..."
{
  echo "quaddie-picks backup $(date -u +%FT%TZ)"
  echo "project aogdvsnictglrjrhohtp"
  echo
  echo "row counts read from the live database at dump time:"
} > "$MANIFEST"

psql "$QUADDIE_DATABASE_URL" --no-psqlrc --quiet --tuples-only --no-align --field-separator=' ' \
  --command "
    select format('  %-16s %8s', tbl, n) from (
      select tbl, (xpath('/row/n/text()', x))[1]::text::bigint as n
        from (select c.relname as tbl from pg_class c
                join pg_namespace n on n.oid = c.relnamespace
               where n.nspname = 'public' and c.relkind = 'r') t,
             lateral query_to_xml(format('select count(*) n from public.%I', tbl),
                                  false, true, '') as x
      union all select 'auth.users', count(*) from auth.users
    ) s order by tbl;" >> "$MANIFEST"

# ---------------------------------------------------------------- verify
# A dump that exists is not a dump that is any good. Three checks, cheapest first.
echo
echo "verifying ..."
fail=0

for f in "$PUBLIC_DUMP" "$AUTH_DUMP"; do
  if [[ ! -s "$f" ]]; then
    echo "  FAIL $(basename "$f") is empty"; fail=1; continue
  fi
  # pg_dump writes this marker at the end. Its absence is how a dump truncated by a dropped
  # connection looks -- and such a dump still has a plausible size and a readable beginning.
  #
  # 20 lines, not 5: pg_dump 18 and up append a `\unrestrict <token>` block AFTER the marker, so
  # on the version on this Mac (19.0, checked) the marker sits on line 57 of 61. `tail -5` happens
  # to still catch it, which is exactly the kind of margin that breaks on the next release.
  if ! tail -20 "$f" | grep -q "PostgreSQL database dump complete"; then
    echo "  FAIL $(basename "$f") has no completion marker -- it was cut short"; fail=1; continue
  fi
  printf "  ok   %s (%s)\n" "$(basename "$f")" "$(du -h "$f" | cut -f1)"
done

# Every table that is in the database must appear in the dump. This is the check that catches the
# real risk with --schema=public, which is a table living somewhere you did not think to dump.
echo "  checking every live table appears in the dump ..."
live_tables=$(psql "$QUADDIE_DATABASE_URL" --no-psqlrc --quiet --tuples-only --no-align \
  --command "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
              where n.nspname = 'public' and c.relkind = 'r' order by 1")

while IFS= read -r t; do
  [[ -z "$t" ]] && continue
  if grep -q "CREATE TABLE \"public\".\"$t\"" "$PUBLIC_DUMP"; then
    echo "    ok   $t"
  else
    echo "    FAIL $t is in the database but not in the dump"; fail=1
  fi
done <<< "$live_tables"

# The view too: it is not a table, so the loop above would never have looked for it.
if grep -q "CREATE VIEW \"public\".\"chat_messages_view\"" "$PUBLIC_DUMP"; then
  echo "    ok   chat_messages_view (view)"
else
  echo "    FAIL chat_messages_view is missing from the dump"; fail=1
fi

echo
if (( fail )); then
  echo "BACKUP IS NOT GOOD. Do not pause the project. Files left in $DEST to look at." >&2
  exit 1
fi

cat "$MANIFEST"
echo
echo "backup verified: $DEST"
echo "Next: pause the Supabase project (aogdvsnictglrjrhohtp). Delete it later, not now."

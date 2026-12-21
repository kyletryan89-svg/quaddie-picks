# Retiring quaddie-picks

The board is finished. The last pick was entered on 14 November 2026, the last deploy was
2 November 2026, and the weekly sync has been running against a database nobody adds to -- today's
11:45 AEDT `sync-results` run touched 0 rows.

This is the wind-down, in the order to do it. **Nothing here deletes anything.** The database and
the Vercel project are both left standing; the only change in this repo is that the scheduled jobs
stop calling them.

## What is in the database

As at 21 December 2026, in `public`:

| table | rows |
|---|---|
| runners | 1,628 |
| picks | 348 |
| sync_log | 188 |
| legs | 136 |
| profiles | 103 |
| meetings | 34 |
| chat_messages | 14 |
| exotic_picks | 1 |
| comments, leg_comments | 0 |

Plus the `chat_messages_view` view, and **131 users in `auth.users`** against 103 `profiles`. The
auth users are the part worth thinking about: they are 131 people who signed up, and they are not
in a `pg_dump` of `public`.

## 1. Stop the sync

Two ways. **This repo's PR is the one to prefer**: it sets `"crons": []` in `vercel.json`, so the
schedule is gone from the project's configuration and the reason is in the git history where the
next person will find it. The `/api/cron/sync-*` routes are left in place -- they are guarded by
`CRON_SECRET` and nothing calls them once the schedule is empty, and deleting them would make the
diff about tidying code rather than about stopping the jobs.

Pausing the Vercel project from the dashboard is fewer clicks and also stops the crons, but it
takes the site down with them, and 131 people have an account on it. Prefer the PR; keep pausing
for when the site itself is being retired (see step 4).

The file is emptied, not deleted. `vercel.json` also pins `"regions": ["syd1"]`, so removing it
would quietly move the functions off Sydney on the next deploy -- a second change, in a PR that is
supposed to be about one thing.

Vercel does not rebuild on a config change alone, so the deployment has to be redeployed for an
empty `crons` to take effect. Confirm afterwards with:

```sh
vercel crons ls          # expect an empty list for this project
```

## 2. Back up, and check the backup

```sh
export QUADDIE_DATABASE_URL=...           # Supabase > Connect > session pooler
./scripts/backup.sh                       # public schema + auth.users, to ~/quaddie-picks-backups/<date>/
```

The script dumps `public` (schema and data), dumps `auth.users` separately, verifies both dumps
list every table that is actually in the database, and writes a manifest of row counts beside
them. It refuses to overwrite an existing dated folder.

## 3. Pause the database

Only after step 2's verification has passed. Supabase dashboard > project `quaddie-picks`
(`aogdvsnictglrjrhohtp`) > Settings > General > Pause project. Delete it later, if nothing is
missed -- a paused project can be restored, a deleted one cannot.

## 4. Decide what the URL does

`quaddie-picks.vercel.app` has 131 signed-up users. If the site is taken down they get a Vercel
404 with no explanation. Three options, roughly in order of kindness:

1. **Redirect to Form Guide.** Anyone who opens the old link lands somewhere that works. A
   one-line `redirects` entry in `vercel.json`, or a domain redirect in the dashboard.
2. **Leave it deployed, with the crons off.** The site keeps working read-only against a paused
   database -- which means it does not work, because a paused database refuses connections. Only
   sensible if the database is left running.
3. **Pause or delete the Vercel project.** Simplest, and the one that gives 131 people a dead link.

Worth noting the two halves come apart: pausing the *database* is what stops the bill and is safe
to do now; pausing the *Vercel project* is a separate decision about the URL, and can wait.

## What does not depend on any of this

Form Guide has its own quaddie code and its own tables (`quaddies`, `quaddie_layer_logs`) and does
not read this project. Checked, not assumed: searching the whole formtool repo for the project ref
`aogdvsnictglrjrhohtp`, for `quaddie-picks` and for `quaddiepicks` finds one hit, a CHANGELOG line
describing Form Guide's own Group Picks board as "the old quaddie-picks board". No connection
string, no URL, no client. Nothing in Form Guide breaks when this project is paused.

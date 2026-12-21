import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

/* The board is retired (docs/RETIREMENT.md). The scheduled syncs are switched off by emptying
   `crons` in vercel.json, and these assertions are what stop them coming back by accident -- a
   revert, a merge, or a copy-paste from an older branch. The sync code itself is left in the repo
   on purpose: it is the record of how the board worked, and nothing calls it with no schedule. */

const config = JSON.parse(readFileSync(new URL('../vercel.json', import.meta.url), 'utf8')) as {
  crons?: unknown[];
  schedules?: Record<string, unknown>;
  regions?: string[];
};

describe('retired: no scheduled jobs', () => {
  it('has no cron jobs', () => {
    expect(config.crons).toEqual([]);
  });

  it('has not been migrated to schedules either', () => {
    // Vercel's replacement for crons. An empty `crons` next to a populated `schedules` would read
    // as switched off while still firing every week.
    expect(config.schedules ?? {}).toEqual({});
  });

  it('still pins the Sydney region', () => {
    // vercel.json is emptied of crons rather than deleted, because deleting it would also drop
    // this -- a silent change of region in a PR that is meant to be about stopping the syncs.
    expect(config.regions).toEqual(['syd1']);
  });
});

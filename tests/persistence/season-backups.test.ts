import { copyFileSync, existsSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { runSeasonHour } from '../../server/src/ai/season-hour.ts';
import { applyCommand, createSeason } from '../../server/src/simulation/season/engine.ts';
import { entriesOf } from '../../server/src/simulation/finance/ledger.ts';
import { backupPath, recoverSeason, SeasonStore } from '../../server/src/persistence/season-store.ts';
import { openDatabase } from '../../server/src/persistence/sql-client.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';

const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function tempDb(): string {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-db-'));
  dirs.push(dir);
  return join(dir, 'season.sqlite');
}

function sortKeys(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(sortKeys);
  if (typeof value === 'object' && value !== null) return Object.fromEntries(Object.entries(value).sort(([a], [b]) => a.localeCompare(b)).map(([k, v]) => [k, sortKeys(v)]));
  return value;
}

function fingerprint(s: SeasonState): string {
  const { ledger, ...rest } = s;
  // Parsed and re-sorted so key order (the journal comes back from SQLite) does not matter.
  return JSON.stringify(sortKeys({ rest, journal: entriesOf(ledger) }));
}

function day(s: SeasonState): void {
  for (let h = 0; h < 24; h++) runSeasonHour(s); // the live loop
}

describe('season SQLite store', () => {
  it('rotates three backups with the online backup API and recovers the newest state from the main file', async () => {
    const path = tempDb();
    const s = createSeason({ seasonId: 'b', seed: 'backups', humans: [], lengthDays: 360 });
    const store = SeasonStore.create(path, s, {}, 1);
    for (let i = 0; i < 5; i++) {
      day(s);
      store.snapshot(s, 10 + i);
      await store.backup();
    }
    expect(existsSync(backupPath(path, 3))).toBe(true);
    expect(existsSync(backupPath(path, 4))).toBe(false);
    await store.close();
    const recovered = recoverSeason(path, 99)!;
    expect(recovered.source).toBe('main');
    expect(recovered.state.day).toBe(5);
    expect(entriesOf(recovered.state.ledger)).toHaveLength(entriesOf(s.ledger).length);
    // Backups are real, openable SQLite databases that hold older snapshots.
    for (const [n, expectedDay] of [[1, 5], [2, 4], [3, 3]] as const) {
      const b = openDatabase(backupPath(path, n));
      expect(b.get<{ d: number }>('SELECT MAX(tick) / 24 AS d FROM snapshots')!.d).toBe(expectedDay);
      b.close();
    }
    await recovered.store.close();
  });

  it('keeps a single-transaction snapshot: journal, projections and snapshot agree', async () => {
    const path = tempDb();
    const s = createSeason({ seasonId: 'p', seed: 'projections', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 360 });
    const store = SeasonStore.create(path, s, {}, 1);
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Proj Co', contributionCents: 700_000 });
    applyCommand(s, 'h1', { type: 'CREATE_PRODUCT', name: 'Proj', segments: ['freelancers'], priceCents: 1900 });
    for (let i = 0; i < 40; i++) day(s);
    store.snapshot(s, 5);
    const db = store.db;
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM journal_entries')!.n).toBe(entriesOf(s.ledger).length);
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM companies')!.n).toBe(s.companies.length);
    expect(db.get<{ name: string }>("SELECT name FROM companies WHERE name = 'Proj Co'")!.name).toBe('Proj Co');
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM products')!.n).toBe(s.products.length);
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM rankings_daily WHERE tick = ?', s.day * 24)!.n).toBe(8);
    expect(db.get<{ n: number }>("SELECT COUNT(*) AS n FROM events_log WHERE kind = 'news'")!.n).toBeGreaterThan(0);
    // Money is stored as integer cents: the debit/credit totals of the journal balance.
    const t = db.get<{ d: number; c: number }>('SELECT SUM(debit_cents) AS d, SUM(credit_cents) AS c FROM journal_lines')!;
    expect(t.d).toBe(t.c);
    // The journal is append-only.
    expect(() => db.run("UPDATE journal_entries SET memo = 'tampered'")).toThrow();
    await store.close();
  });

  it('prunes old snapshots but keeps month boundaries', async () => {
    const path = tempDb();
    const s = createSeason({ seasonId: 'pr', seed: 'prune', humans: [], lengthDays: 360 });
    const store = SeasonStore.create(path, s, {}, 1);
    for (let i = 0; i < 65; i++) {
      day(s);
      store.snapshot(s, 10 + i);
    }
    const ticks = store.db.all<{ tick: number }>('SELECT tick FROM snapshots ORDER BY tick').map((r) => r.tick / 24);
    expect(ticks.filter((d) => d % 30 === 0)).toEqual([0, 30, 60]);
    expect(ticks.length).toBeLessThanOrEqual(3 + 8);
    expect(ticks.at(-1)).toBe(65);
    await store.close();
  });

  it('recovers from a corrupted newest snapshot with the previous one plus the command log', async () => {
    const path = tempDb();
    const s = createSeason({ seasonId: 'c', seed: 'corrupt', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 360 });
    const store = SeasonStore.create(path, s, {}, 1);
    const log = (cmd: Record<string, unknown>, id: string) => {
      const seq = store.appendCommand({ id, participantId: 'h1', payload: cmd, tick: s.day * 24, nowMs: 5 });
      store.finishCommand(seq, applyCommand(s, 'h1', cmd));
    };
    log({ type: 'CREATE_COMPANY', name: 'Crash Co', contributionCents: 700_000 }, 'cmd-00000001');
    for (let i = 0; i < 6; i++) {
      day(s);
      store.snapshot(s, 10 + i);
    }
    log({ type: 'CREATE_PRODUCT', name: 'After', segments: ['freelancers'], priceCents: 2000 }, 'cmd-00000002');
    // Reference: what an uninterrupted server holds right after the second command (day 6).
    const reference = fingerprint(s);
    day(s); // day 7 is reached but never snapshotted: the server dies here
    // Corrupt the newest snapshot (day 6).
    store.db.run("UPDATE snapshots SET state_json = '{\"tampered\":true}' WHERE tick = 144");
    await store.close();
    const recovered = recoverSeason(path, 99)!;
    expect(recovered.warnings.join(' ')).toMatch(/snapshot 144 skipped/);
    // Replay reaches the day of the last logged command, and the command itself is re-applied.
    expect(recovered.state.day).toBe(6);
    expect(recovered.state.products.some((p) => p.name === 'After')).toBe(true);
    expect(recovered.replayedCommands).toBeGreaterThanOrEqual(1);
    // The recovered state equals the uninterrupted one at the same moment, journal included.
    expect(fingerprint(recovered.state)).toEqual(reference);
    await recovered.store.close();
  });

  it('falls back to the newest backup when the main file is not a database, keeping the broken file aside', async () => {
    const path = tempDb();
    const s = createSeason({ seasonId: 'f', seed: 'fallback', humans: [], lengthDays: 360 });
    const store = SeasonStore.create(path, s, {}, 1);
    for (let i = 0; i < 3; i++) {
      day(s);
      store.snapshot(s, 10 + i);
    }
    await store.backup();
    day(s);
    store.snapshot(s, 20);
    await store.close();
    writeFileSync(path, 'this is not a sqlite database', 'utf8');
    for (const suffix of ['-wal', '-shm']) rmSync(path + suffix, { force: true });
    const recovered = recoverSeason(path, 777)!;
    expect(recovered.source).toBe('backup1');
    expect(recovered.state.day).toBe(3);
    expect(readdirSync(join(path, '..')).some((f) => f.includes('.corrupt-777'))).toBe(true);
    await recovered.store.close();
    // The recovered file is now the main file and opens normally.
    const again = recoverSeason(path, 778)!;
    expect(again.source).toBe('main');
    expect(again.state.day).toBe(3);
    await again.store.close();
  });

  it('returns undefined with no file and throws when every copy is unreadable', () => {
    const path = tempDb();
    expect(recoverSeason(path, 1)).toBeUndefined();
    writeFileSync(path, 'garbage', 'utf8');
    copyFileSync(path, backupPath(path, 1));
    expect(() => recoverSeason(path, 2)).toThrow(/not recoverable/);
  });
});

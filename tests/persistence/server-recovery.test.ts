import { existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';
import { serializeLegacySeason } from '../../server/src/persistence/legacy-json.ts';
import { hashSecret } from '../../server/src/persistence/global-store.ts';
import { entriesOf } from '../../server/src/simulation/finance/ledger.ts';
import { createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];

afterEach(async () => {
  for (const s of servers.splice(0)) await s.stop().catch(() => undefined);
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-rec-'));
  dirs.push(dir);
  return dir;
}

function server(dataDir: string, extra: { seasonLengthDays?: number } = {}): GameServer {
  const s = new GameServer({ dataDir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: extra.seasonLengthDays ?? 720 });
  servers.push(s);
  return s;
}

/** Same sequence of operations for the crashed server and for the uninterrupted reference. */
function playScript(s: GameServer, until: 'before-crash' | 'after-crash'): string[] {
  const results: string[] = [];
  const cmd = (id: string, body: Record<string, unknown>) => {
    const out = s.runtime.submitCommand('seat1', id, body);
    results.push(`${out.status}:${JSON.stringify(out.result)}`);
  };
  if (until === 'before-crash') {
    expect(s.login('Ada', 'ada-secret-123').ok).toBe(true);
    cmd('cmd-create-01', { type: 'CREATE_COMPANY', name: 'Phoenix', contributionCents: 700_000 });
    cmd('cmd-product-1', { type: 'CREATE_PRODUCT', name: 'Ember', segments: ['freelancers'], priceCents: 1900 });
    s.advanceDays(15);
    cmd('cmd-market-01', { type: 'SET_MARKETING_BUDGET', productId: 'product_26', dailyBudgetCents: 3000 });
    cmd('cmd-topup-01', { type: 'TOP_UP_CAPITAL', amountCents: 50_000 });
  } else {
    s.advanceDays(10);
  }
  return results;
}

function fingerprint(state: SeasonState): unknown {
  const { ledger, ...rest } = state;
  return JSON.parse(JSON.stringify({ rest, journal: entriesOf(ledger) }));
}

describe('server recovery', () => {
  it('after a crash between snapshots the recovered season equals an uninterrupted run, with no accepted command lost', () => {
    const dir = tempDir();
    const crashed = server(dir);
    const before = playScript(crashed, 'before-crash');
    // Two commands were accepted after the last (day 15) snapshot; the process dies right here:
    // the database handle is dropped without the shutdown snapshot.
    crashed.runtime.store.db.close();
    crashed.runtime.global.close();
    servers.splice(servers.indexOf(crashed), 1);

    const recovered = server(dir);
    expect(recovered.bootNotes.join(' ')).toMatch(/Recovered season_1 from main at day 15 \(\+2 replayed commands\)/);
    expect(recovered.season.day).toBe(15);
    expect(recovered.runtime.accountList().map((a) => a.name)).toEqual(['Ada']);

    const reference = server(tempDir());
    const same = playScript(reference, 'before-crash');
    expect(same).toEqual(before);
    expect(fingerprint(recovered.season)).toEqual(fingerprint(reference.season));
    // The retried command id is recognized: no second effect.
    const retry = recovered.runtime.submitCommand('seat1', 'cmd-topup-01', { type: 'TOP_UP_CAPITAL', amountCents: 50_000 });
    expect(retry.status).toBe('duplicate');
    expect(fingerprint(recovered.season)).toEqual(fingerprint(reference.season));
    // And the clock keeps going identically afterwards.
    recovered.advanceDays(10);
    reference.advanceDays(10);
    expect(fingerprint(recovered.season)).toEqual(fingerprint(reference.season));
  });

  it('recovers a season whose main database file was destroyed from the newest backup', async () => {
    const dir = tempDir();
    const first = server(dir);
    first.login('Ada', 'ada-secret-123');
    first.runtime.submitCommand('seat1', 'cmd-create-01', { type: 'CREATE_COMPANY', name: 'Backed Up', contributionCents: 600_000 });
    first.advanceDays(30); // day 30 closes a game month and rotates a backup
    await first.runtime.store.backup();
    first.advanceDays(5);
    first.runtime.store.db.close();
    first.runtime.global.close();
    servers.splice(servers.indexOf(first), 1);
    const main = join(dir, 'seasons', 'season_1.sqlite');
    for (const f of ['', '-wal', '-shm']) rmSync(main + f, { force: true });
    writeFileSync(main, 'destroyed', 'utf8');

    const second = server(dir);
    expect(second.bootNotes.join(' ')).toMatch(/Recovered season_1 from backup1/);
    expect(second.season.day).toBe(30);
    expect(second.season.companies[0]!.name).toBe('Backed Up');
    expect(readdirSync(join(dir, 'seasons')).some((f) => f.includes('.corrupt-'))).toBe(true);
    second.advanceDays(1);
    expect(second.season.day).toBe(31);
  });

  it('imports the JSON files of the first server once: season, seat accounts, counter and archive', async () => {
    const dir = tempDir();
    mkdirSync(join(dir, 'archive'), { recursive: true });
    const old: SeasonState = createSeason({ seasonId: 'season_3', seed: 'local-3', humans: [{ id: 'seat1', name: 'Open seat 1' }, { id: 'seat2', name: 'Open seat 2' }], lengthDays: 720 });
    for (let i = 0; i < 20; i++) stepDay(old);
    writeFileSync(join(dir, 'season.json'), serializeLegacySeason(old), 'utf8');
    writeFileSync(join(dir, 'registry.json'), JSON.stringify({ seasonCounter: 3, accounts: [{ participantId: 'seat1', name: 'Veteran', secretHash: hashSecret('veteran-secret-1') }] }), 'utf8');
    writeFileSync(join(dir, 'archive', 'season_2.json'), JSON.stringify({ seasonId: 'season_2', endedDay: 720, rankings: [{ rank: 1, companyName: 'Old Glory', participantName: 'Veteran' }], secondary: {} }), 'utf8');

    const s = server(dir);
    expect(s.season.seasonId).toBe('season_3');
    expect(s.season.day).toBe(20);
    expect(s.bootNotes.join(' ')).toMatch(/Imported legacy JSON files/);
    expect(s.login('Veteran', 'veteran-secret-1')).toMatchObject({ ok: true, participantId: 'seat1' });
    expect(s.login('Veteran', 'not-the-secret')).toMatchObject({ ok: false, code: 'WRONG_SECRET' });
    expect(s.archivedSeasons()).toHaveLength(1);
    expect(existsSync(join(dir, 'season.json'))).toBe(false);
    expect(existsSync(join(dir, 'season.json.imported'))).toBe(true);
    await s.stop();
    servers.splice(servers.indexOf(s), 1);

    // A second start does not import again and continues the season from SQLite.
    const again = server(dir);
    expect(again.season.day).toBe(20);
    expect(again.bootNotes.join(' ')).not.toMatch(/Imported legacy/);
    expect(again.runtime.global.seasonCounter()).toBe(3);
    again.advanceDays(1);
    expect(again.season.day).toBe(21);
  });

  it('numbers seasons across restarts and keeps the archive of finished seasons', async () => {
    const dir = tempDir();
    const a = server(dir, { seasonLengthDays: 30 });
    a.login('Ada', 'ada-secret-123');
    a.runtime.submitCommand('seat1', 'cmd-create-01', { type: 'CREATE_COMPANY', name: 'Short Run', contributionCents: 500_000 });
    a.advanceDays(30);
    expect(a.season.seasonId).toBe('season_2');
    await a.stop();
    servers.splice(servers.indexOf(a), 1);
    const b = server(dir, { seasonLengthDays: 30 });
    expect(b.season.seasonId).toBe('season_2');
    expect(b.archivedSeasons()).toHaveLength(1);
    expect(existsSync(join(dir, 'seasons', 'season_1.sqlite'))).toBe(true); // the finished season stays on disk
  });
});

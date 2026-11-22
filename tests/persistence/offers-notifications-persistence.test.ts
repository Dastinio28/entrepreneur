import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { checksumOf, stateToJson } from '../../server/src/persistence/season-snapshot.ts';
import { recoverSeason, SeasonStore } from '../../server/src/persistence/season-store.ts';
import { openDatabase } from '../../server/src/persistence/sql-client.ts';
import { applyCommand, createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';

const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function playedSeason() {
  const s = createSeason({ seasonId: 'p', seed: 'persist-offers', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 360 });
  applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: 1_000_000 });
  const c = s.candidates[0]!;
  applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents });
  const second = s.candidates.find((x) => x.id !== c.id)!;
  applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: second.id, salaryCents: second.askingSalaryCents });
  for (let i = 0; i < 4; i++) stepDay(s);
  return s;
}

describe('hire offers and notifications persistence', () => {
  it('survive a snapshot round trip', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-offers-'));
    dirs.push(dir);
    const path = join(dir, 'season.sqlite');
    const s = playedSeason();
    expect(s.hireOffers.length).toBe(2);
    expect(s.notifications.length).toBeGreaterThan(0);
    const store = SeasonStore.create(path, s, {}, 1);
    store.snapshot(s, 2);
    await store.close();
    const recovered = recoverSeason(path, 3)!;
    expect(recovered.state.hireOffers).toEqual(s.hireOffers);
    expect(recovered.state.notifications).toEqual(s.notifications);
    await recovered.store.close();
  });

  it('a snapshot written before these fields existed loads with empty lists', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-old-'));
    dirs.push(dir);
    const path = join(dir, 'season.sqlite');
    const s = playedSeason();
    const store = SeasonStore.create(path, s, {}, 1);
    store.snapshot(s, 2);
    await store.close();
    const parsed = JSON.parse(stateToJson(s)) as Record<string, unknown>;
    delete parsed.hireOffers;
    delete parsed.notifications;
    const json = JSON.stringify(parsed);
    const db = openDatabase(path);
    db.run('UPDATE snapshots SET state_json = ?, checksum = ? WHERE tick = ?', json, checksumOf(json), s.day * 24);
    db.close();
    const recovered = recoverSeason(path, 3)!;
    expect(recovered.state.hireOffers).toEqual([]);
    expect(recovered.state.notifications).toEqual([]);
    expect(recovered.state.day).toBe(s.day);
    await recovered.store.close();
  });
});

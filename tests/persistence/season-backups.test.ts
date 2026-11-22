import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { backupPath, loadSeason, saveSeason } from '../../server/src/persistence/season-store.ts';

const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function tempFile(): string {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-bak-'));
  dirs.push(dir);
  return join(dir, 'season.json');
}

describe('season backups', () => {
  it('rotates three backups and keeps the newest state in the main file', () => {
    const path = tempFile();
    const s = createSeason({ seasonId: 'b', seed: 'backups', humans: [], lengthDays: 360 });
    for (let i = 0; i < 5; i++) {
      runAiAgents(s);
      stepDay(s);
      saveSeason(path, s);
    }
    expect(existsSync(backupPath(path, 3))).toBe(true);
    expect(existsSync(backupPath(path, 4))).toBe(false);
    expect(loadSeason(path)!.day).toBe(5);
    expect(loadSeason(backupPath(path, 1))!.day).toBe(4);
    expect(loadSeason(backupPath(path, 3))!.day).toBe(2);
  });

  it('recovers from a corrupted main file with the newest backup', () => {
    const path = tempFile();
    const s = createSeason({ seasonId: 'c', seed: 'corrupt', humans: [], lengthDays: 360 });
    stepDay(s);
    saveSeason(path, s);
    stepDay(s);
    saveSeason(path, s);
    writeFileSync(path, '{"format":"entrepreneur-season","version":1,"state":', 'utf8');
    const back = loadSeason(path)!;
    expect(back.day).toBe(1);
    expect(back.seasonId).toBe('c');
  });

  it('returns undefined with no file and throws when every copy is unreadable', () => {
    const path = tempFile();
    expect(loadSeason(path)).toBeUndefined();
    writeFileSync(path, 'garbage', 'utf8');
    expect(() => loadSeason(path)).toThrow();
  });
});

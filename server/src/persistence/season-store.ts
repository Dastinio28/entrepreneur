/**
 * Season persistence v1: a versioned JSON snapshot written atomically (temp file + rename).
 * The ledger is stored as its journal and rebuilt by re-posting every entry, so a loaded
 * season passes the same validation as a live one. Decided by default (night of 22/11): JSON
 * snapshots first; the SQLite schema in migrations/ stays the target for Phase 6.
 */
import { copyFileSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import type { JournalEntry } from '../../../shared/models/index.ts';
import { createLedger, entriesOf, postEntry, registerEntity } from '../simulation/finance/ledger.ts';
import type { SeasonState } from '../simulation/season/state.ts';

export const SAVE_FORMAT = 'entrepreneur-season';
export const SAVE_VERSION = 1;

interface SaveFile {
  readonly format: typeof SAVE_FORMAT;
  readonly version: number;
  readonly state: Omit<SeasonState, 'ledger'>;
  readonly journal: readonly JournalEntry[];
}

export function serializeSeason(state: SeasonState): string {
  const { ledger, ...rest } = state;
  const file: SaveFile = { format: SAVE_FORMAT, version: SAVE_VERSION, state: rest, journal: entriesOf(ledger) };
  return JSON.stringify(file);
}

export function deserializeSeason(text: string): SeasonState {
  const file = JSON.parse(text) as SaveFile;
  if (file.format !== SAVE_FORMAT) throw new Error('Not an ENTREPRENEUR season save');
  if (file.version !== SAVE_VERSION) throw new Error(`Unsupported save version ${file.version}`);
  let ledger = createLedger(file.state.seasonId);
  for (const p of file.state.participants) ledger = registerEntity(ledger, p.personEntityId, 'person');
  for (const c of file.state.companies) ledger = registerEntity(ledger, c.id, 'company');
  for (const entry of file.journal) ledger = postEntry(ledger, entry);
  return { ...file.state, ledger } as SeasonState;
}

/** Number of rotated backups kept next to the season file (`.bak1` newest … `.bak3` oldest). */
export const BACKUP_COUNT = 3;

export function backupPath(path: string, n: number): string {
  return `${path}.bak${n}`;
}

/**
 * Writes the season atomically. The previous good file is rotated into `.bak1..bak3` first, so a
 * corrupted or half-written save never leaves the season without a recoverable copy.
 */
export function saveSeason(path: string, state: SeasonState): void {
  mkdirSync(dirname(path), { recursive: true });
  const tmp = `${path}.tmp`;
  writeFileSync(tmp, serializeSeason(state), 'utf8');
  if (existsSync(path)) {
    for (let n = BACKUP_COUNT - 1; n >= 1; n--) {
      if (existsSync(backupPath(path, n))) renameSync(backupPath(path, n), backupPath(path, n + 1));
    }
    copyFileSync(path, backupPath(path, 1));
  }
  renameSync(tmp, path);
}

/**
 * Loads the season, falling back to the newest readable backup when the main file is corrupt.
 * Returns undefined only when no file exists at all; throws when every copy is unreadable.
 */
export function loadSeason(path: string): SeasonState | undefined {
  const candidates = [path, ...Array.from({ length: BACKUP_COUNT }, (_, i) => backupPath(path, i + 1))].filter((p) => existsSync(p));
  if (candidates.length === 0) return undefined;
  let lastError: unknown;
  for (const candidate of candidates) {
    try {
      return deserializeSeason(readFileSync(candidate, 'utf8'));
    } catch (error) {
      lastError = error;
    }
  }
  throw lastError;
}

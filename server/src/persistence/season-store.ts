/**
 * Season persistence v1: a versioned JSON snapshot written atomically (temp file + rename).
 * The ledger is stored as its journal and rebuilt by re-posting every entry, so a loaded
 * season passes the same validation as a live one. Decided by default (night of 22/11): JSON
 * snapshots first; the SQLite schema in migrations/ stays the target for Phase 6.
 */
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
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

export function saveSeason(path: string, state: SeasonState): void {
  mkdirSync(dirname(path), { recursive: true });
  const tmp = `${path}.tmp`;
  writeFileSync(tmp, serializeSeason(state), 'utf8');
  renameSync(tmp, path);
}

export function loadSeason(path: string): SeasonState | undefined {
  if (!existsSync(path)) return undefined;
  return deserializeSeason(readFileSync(path, 'utf8'));
}

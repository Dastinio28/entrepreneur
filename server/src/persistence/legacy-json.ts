/**
 * Reader for the JSON season saves of the first local server (`season.json`, format version 1),
 * kept only so existing saves can be imported into SQLite (see global-store.ts `importLegacyJson`).
 * The ledger was stored as its journal and rebuilt by re-posting every entry.
 */
import type { JournalEntry } from '../../../shared/models/index.ts';
import { createLedger, entriesOf, postEntry, registerEntity } from '../simulation/finance/ledger.ts';
import type { SeasonState } from '../simulation/season/state.ts';

export const LEGACY_SAVE_FORMAT = 'entrepreneur-season';
export const LEGACY_SAVE_VERSION = 1;

interface LegacySaveFile {
  readonly format: typeof LEGACY_SAVE_FORMAT;
  readonly version: number;
  readonly state: Omit<SeasonState, 'ledger'>;
  readonly journal: readonly JournalEntry[];
}

export function serializeLegacySeason(state: SeasonState): string {
  const { ledger, ...rest } = state;
  const file: LegacySaveFile = { format: LEGACY_SAVE_FORMAT, version: LEGACY_SAVE_VERSION, state: rest, journal: entriesOf(ledger) };
  return JSON.stringify(file);
}

export function deserializeLegacySeason(text: string): SeasonState {
  const file = JSON.parse(text) as LegacySaveFile;
  if (file.format !== LEGACY_SAVE_FORMAT) throw new Error('Not an ENTREPRENEUR season save');
  if (file.version !== LEGACY_SAVE_VERSION) throw new Error(`Unsupported save version ${file.version}`);
  let ledger = createLedger(file.state.seasonId);
  for (const p of file.state.participants) ledger = registerEntity(ledger, p.personEntityId, 'person');
  for (const c of file.state.companies) ledger = registerEntity(ledger, c.id, 'company');
  for (const entry of file.journal) ledger = postEntry(ledger, entry);
  return { ...file.state, hireOffers: file.state.hireOffers ?? [], notifications: file.state.notifications ?? [], ledger } as SeasonState;
}

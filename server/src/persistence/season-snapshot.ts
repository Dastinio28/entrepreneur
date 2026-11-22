/**
 * Season snapshots. A snapshot is the season state WITHOUT its ledger (stored as JSON, versioned,
 * checksummed) plus the journal rows and projections written in the SAME transaction. The ledger of
 * a restored season is rebuilt by re-posting the first `journal_entries` journal rows, so a loaded
 * season passes the same validation as a live one.
 */
import { createHash } from 'node:crypto';
import type { JournalEntry } from '../../../shared/models/index.ts';
import { createLedger, entriesOf, postEntry, registerEntity } from '../simulation/finance/ledger.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import type { SqlClient } from './sql-client.ts';
import { rebuildProjections } from './season-projections.ts';

export const SNAPSHOT_SCHEMA_VERSION = 1;
export const RULESET_VERSION = '1';
export const SERVER_BUILD = 'local-1';

/** Snapshots older than this many recent ones are pruned, except month boundaries (every 30th day). */
const KEEP_RECENT_SNAPSHOTS = 8;

export interface SnapshotRow {
  readonly tick: number;
  readonly schema_version: number;
  readonly ruleset_version: string;
  readonly state_json: string;
  readonly checksum: string;
  readonly last_command_sequence: number;
  readonly journal_entries: number;
}

export class SnapshotError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SnapshotError';
  }
}

export function checksumOf(text: string): string {
  return createHash('sha256').update(text, 'utf8').digest('hex');
}

export function stateToJson(state: SeasonState): string {
  const { ledger: _ledger, ...rest } = state;
  return JSON.stringify(rest);
}

interface JournalRow {
  number: number;
  id: string;
  tick: number;
  type: string;
  memo: string;
  cause_id: string | null;
}

interface LineRow {
  entry_number: number;
  entity_id: string;
  account_code: number;
  debit_cents: number;
  credit_cents: number;
}

/** Appends the journal entries the database does not hold yet (the journal is append-only). */
function appendJournal(db: SqlClient, state: SeasonState): void {
  const entries = entriesOf(state.ledger);
  const stored = db.get<{ n: number }>('SELECT COALESCE(MAX(number), 0) AS n FROM journal_entries')?.n ?? 0;
  const entities = [
    ...state.participants.map((p) => ({ id: p.personEntityId, kind: 'person', tick: 0 })),
    ...state.companies.map((c) => ({ id: c.id, kind: 'company', tick: c.foundedDay * 24 })),
  ];
  for (const e of entities) db.run('INSERT OR IGNORE INTO entities (id, kind, created_tick) VALUES (?, ?, ?)', e.id, e.kind, e.tick);
  for (let i = stored; i < entries.length; i++) {
    const entry = entries[i] as JournalEntry;
    db.run('INSERT INTO journal_entries (number, id, tick, type, memo, cause_id) VALUES (?, ?, ?, ?, ?, ?)', i + 1, entry.id, entry.tick, entry.type, entry.memo, entry.causeId);
    entry.lines.forEach((l, n) => {
      db.run('INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (?, ?, ?, ?, ?, ?)', i + 1, n, l.entityId, l.accountCode, l.debitCents, l.creditCents);
    });
  }
}

/** Writes snapshot + journal + projections in one transaction, then prunes old snapshots. */
export function writeSnapshot(db: SqlClient, state: SeasonState, lastCommandSequence: number, nowMs: number): void {
  const json = stateToJson(state);
  const tick = state.day * 24 + (state.hour ?? 0);
  db.transaction(() => {
    appendJournal(db, state);
    db.run(
      `INSERT OR REPLACE INTO snapshots (tick, schema_version, ruleset_version, server_build, state_json, checksum, created_at_ms, last_command_sequence, journal_entries)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      tick,
      SNAPSHOT_SCHEMA_VERSION,
      RULESET_VERSION,
      SERVER_BUILD,
      json,
      checksumOf(json),
      nowMs,
      lastCommandSequence,
      entriesOf(state.ledger).length,
    );
    rebuildProjections(db, state);
    db.run(
      `DELETE FROM snapshots WHERE tick % 720 <> 0 AND tick NOT IN (SELECT tick FROM snapshots ORDER BY tick DESC LIMIT ?)`,
      KEEP_RECENT_SNAPSHOTS,
    );
  });
}

/** Snapshot rows, newest first. Rows are not validated here. */
export function listSnapshots(db: SqlClient): SnapshotRow[] {
  return db.all<SnapshotRow>(
    'SELECT tick, schema_version, ruleset_version, state_json, checksum, last_command_sequence, journal_entries FROM snapshots ORDER BY tick DESC',
  );
}

/** Rebuilds a season from one snapshot row; throws SnapshotError when the row cannot be trusted. */
export function restoreSnapshot(db: SqlClient, row: SnapshotRow): SeasonState {
  if (row.schema_version !== SNAPSHOT_SCHEMA_VERSION) throw new SnapshotError(`Unsupported snapshot schema ${row.schema_version}`);
  if (checksumOf(row.state_json) !== row.checksum) throw new SnapshotError(`Snapshot at tick ${row.tick} fails its checksum`);
  let parsed: Omit<SeasonState, 'ledger'>;
  try {
    parsed = JSON.parse(row.state_json) as Omit<SeasonState, 'ledger'>;
  } catch {
    throw new SnapshotError(`Snapshot at tick ${row.tick} is not valid JSON`);
  }
  let ledger = createLedger(parsed.seasonId);
  for (const p of parsed.participants) ledger = registerEntity(ledger, p.personEntityId, 'person');
  for (const c of parsed.companies) ledger = registerEntity(ledger, c.id, 'company');
  const entries = db.all<JournalRow>('SELECT number, id, tick, type, memo, cause_id FROM journal_entries WHERE number <= ? ORDER BY number', row.journal_entries);
  if (entries.length !== row.journal_entries) throw new SnapshotError(`Snapshot at tick ${row.tick} expects ${row.journal_entries} journal entries, found ${entries.length}`);
  const lines = db.all<LineRow>('SELECT entry_number, entity_id, account_code, debit_cents, credit_cents FROM journal_lines WHERE entry_number <= ? ORDER BY entry_number, line_no', row.journal_entries);
  const byEntry = new Map<number, LineRow[]>();
  for (const l of lines) {
    const bucket = byEntry.get(l.entry_number);
    if (bucket === undefined) byEntry.set(l.entry_number, [l]);
    else bucket.push(l);
  }
  try {
    for (const e of entries) {
      const entry = {
        id: e.id,
        seasonId: parsed.seasonId,
        tick: e.tick,
        type: e.type,
        memo: e.memo,
        causeId: e.cause_id,
        lines: (byEntry.get(e.number) ?? []).map((l) => ({ entityId: l.entity_id, accountCode: l.account_code, debitCents: l.debit_cents, creditCents: l.credit_cents })),
      } as unknown as JournalEntry;
      ledger = postEntry(ledger, entry);
    }
  } catch (error) {
    throw new SnapshotError(`Snapshot at tick ${row.tick}: journal does not replay (${error instanceof Error ? error.message : String(error)})`);
  }
  // Fields added after the first saves default to empty so older snapshots keep loading.
  return { ...parsed, hireOffers: parsed.hireOffers ?? [], notifications: parsed.notifications ?? [], ledger } as SeasonState;
}

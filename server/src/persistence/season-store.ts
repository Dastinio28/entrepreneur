/**
 * Season persistence on SQLite (one database file per season, see migrations/season).
 *
 * - Every accepted human command is appended to the `commands` table BEFORE it is applied
 *   (write-ahead log); a retried (participant, command id) returns the stored result.
 * - Snapshots (state + journal rows + projections) are written in one transaction.
 * - Recovery = newest valid snapshot + replay of the commands logged after it. A snapshot that fails
 *   its checksum, does not parse, or whose journal does not replay is skipped for the next older one.
 * - Rotating backups (`.bak1` newest … `.bak3`) are written with the SQLite online backup API. If the
 *   main file is unreadable the newest recoverable backup replaces it (the broken file is kept aside).
 */
import { copyFileSync, existsSync, mkdirSync, renameSync, rmSync } from 'node:fs';
import { dirname } from 'node:path';
import { runSeasonHour } from '../ai/season-hour.ts';
import type { CommandSource } from '../../../shared/constants/command-types.ts';
import { applyCommand } from '../simulation/season/engine.ts';
import type { CommandResult } from '../simulation/season/engine.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { applyMigrations, SEASON_MIGRATIONS_DIR } from './migrate.ts';
import { listSnapshots, restoreSnapshot, writeSnapshot } from './season-snapshot.ts';
import { openDatabase } from './sql-client.ts';
import type { SqlClient } from './sql-client.ts';

/** Number of rotated backups kept next to the season database (`.bak1` newest … `.bak3` oldest). */
export const BACKUP_COUNT = 3;

export function backupPath(path: string, n: number): string {
  return `${path}.bak${n}`;
}

export interface LoggedCommand {
  readonly sequence: number;
  readonly tick: number;
  readonly result: CommandResult | undefined;
}

export interface SeasonRecovery {
  readonly store: SeasonStore;
  readonly state: SeasonState;
  /** Which copy was loaded: the main file or a backup number. */
  readonly source: 'main' | `backup${number}`;
  /** Commands replayed on top of the snapshot. */
  readonly replayedCommands: number;
  /** Why newer copies or snapshots were skipped (empty when nothing was wrong). */
  readonly warnings: readonly string[];
}

function openSeasonDb(path: string, nowMs: number): SqlClient {
  const db = openDatabase(path);
  try {
    applyMigrations(db, SEASON_MIGRATIONS_DIR, nowMs);
    return db;
  } catch (error) {
    db.close();
    throw error;
  }
}

export class SeasonStore {
  readonly path: string;
  readonly db: SqlClient;
  private lastSequence: number;
  private pendingBackup: Promise<void> = Promise.resolve();

  private constructor(path: string, db: SqlClient) {
    this.path = path;
    this.db = db;
    this.lastSequence = db.get<{ n: number }>('SELECT COALESCE(MAX(sequence), 0) AS n FROM commands')?.n ?? 0;
  }

  /** Wraps an already opened and migrated season database (used by recovery). */
  static wrap(path: string, db: SqlClient): SeasonStore {
    return new SeasonStore(path, db);
  }

  /** Creates the database of a brand-new season and writes its first snapshot. */
  static create(path: string, state: SeasonState, meta: Readonly<Record<string, string>>, nowMs: number): SeasonStore {
    if (existsSync(path)) throw new Error(`Season database already exists: ${path}`);
    mkdirSync(dirname(path), { recursive: true });
    const store = new SeasonStore(path, openSeasonDb(path, nowMs));
    store.db.transaction(() => {
      const put = (key: string, value: string) => store.db.run('INSERT OR REPLACE INTO season_meta (key, value) VALUES (?, ?)', key, value);
      put('season_id', state.seasonId);
      put('seed', state.seed);
      put('capacity', String(state.capacity));
      put('end_day', String(state.endDay));
      for (const [k, v] of Object.entries(meta)) put(k, v);
    });
    store.snapshot(state, nowMs);
    return store;
  }

  /** Sequence number of the newest logged command (0 when the log is empty). */
  get lastCommandSequence(): number {
    return this.lastSequence;
  }

  /** The stored result of an already seen command id, if any (idempotent retries). */
  findCommand(participantId: string, id: string): LoggedCommand | undefined {
    const row = this.db.get<{ sequence: number; applied_after_tick: number; result_json: string | null }>('SELECT sequence, applied_after_tick, result_json FROM commands WHERE participant_id = ? AND id = ?', participantId, id);
    if (row === undefined) return undefined;
    return { sequence: row.sequence, tick: row.applied_after_tick, result: row.result_json === null ? undefined : (JSON.parse(row.result_json) as CommandResult) };
  }

  /**
   * Write-ahead: records the command as accepted before it is applied. Returns its sequence.
   * `source` is `human` (players) or `system` (activities the server derives from presence).
   */
  appendCommand(input: { id: string; participantId: string; payload: unknown; tick: number; nowMs: number; source?: CommandSource }): number {
    const type = typeof input.payload === 'object' && input.payload !== null && typeof (input.payload as { type?: unknown }).type === 'string' ? (input.payload as { type: string }).type : 'UNKNOWN';
    const sequence = this.lastSequence + 1;
    this.db.run(
      `INSERT INTO commands (sequence, id, participant_id, source, type, payload_json, applied_after_tick, status, received_at_ms)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'accepted', ?)`,
      sequence,
      input.id,
      input.participantId,
      input.source ?? 'human',
      type,
      JSON.stringify(input.payload ?? null),
      input.tick,
      input.nowMs,
    );
    this.lastSequence = sequence;
    return sequence;
  }

  /** Stores the outcome of a logged command; a refusal flips the row to `rejected`. */
  finishCommand(sequence: number, result: CommandResult): void {
    if (result.ok) this.db.run('UPDATE commands SET result_json = ? WHERE sequence = ?', JSON.stringify(result), sequence);
    else this.db.run("UPDATE commands SET status = 'rejected', reject_code = ?, result_json = ? WHERE sequence = ?", result.code, JSON.stringify(result), sequence);
  }

  snapshot(state: SeasonState, nowMs: number): void {
    writeSnapshot(this.db, state, this.lastSequence, nowMs);
  }

  /** Rotates `.bak1..bak3` and writes a fresh `.bak1` with the online backup API. Calls are serialized. */
  backup(): Promise<void> {
    const run = async () => {
      const tmp = `${this.path}.bak.tmp`;
      rmSync(tmp, { force: true });
      await this.db.backupTo(tmp);
      for (let n = BACKUP_COUNT - 1; n >= 1; n--) if (existsSync(backupPath(this.path, n))) renameSync(backupPath(this.path, n), backupPath(this.path, n + 1));
      renameSync(tmp, backupPath(this.path, 1));
    };
    this.pendingBackup = this.pendingBackup.then(run, run);
    return this.pendingBackup;
  }

  async close(): Promise<void> {
    await this.pendingBackup.catch(() => undefined);
    this.db.close();
  }
}

/**
 * Re-applies the human and system commands logged after a snapshot, stepping game hours exactly like
 * the live loop (runSeasonHour), so the activities derived from presence replay at the same tick.
 */
function replayCommands(db: SqlClient, state: SeasonState, afterSequence: number): number {
  const rows = db.all<{ participant_id: string; source: CommandSource; payload_json: string; applied_after_tick: number; status: string }>(
    "SELECT participant_id, source, payload_json, applied_after_tick, status FROM commands WHERE sequence > ? AND source IN ('human', 'system') ORDER BY sequence",
    afterSequence,
  );
  let replayed = 0;
  for (const row of rows) {
    while (state.status === 'running' && state.day * 24 + (state.hour ?? 0) < row.applied_after_tick) runSeasonHour(state);
    if (row.status !== 'accepted') continue;
    applyCommand(state, row.participant_id, JSON.parse(row.payload_json), row.source);
    replayed += 1;
  }
  return replayed;
}

interface Attempt {
  readonly state: SeasonState;
  readonly replayed: number;
}

/** Tries the snapshots of one database file, newest first. Throws when none is usable. */
function recoverFrom(db: SqlClient, warnings: string[], label: string): Attempt {
  const check = db.get<{ quick_check: string }>('PRAGMA quick_check');
  if (check?.quick_check !== 'ok') throw new Error(`${label}: integrity check failed`);
  for (const row of listSnapshots(db)) {
    try {
      const state = restoreSnapshot(db, row);
      const replayed = replayCommands(db, state, row.last_command_sequence);
      return { state, replayed };
    } catch (error) {
      warnings.push(`${label}: snapshot ${row.tick} skipped: ${error instanceof Error ? error.message : String(error)}`);
    }
  }
  throw new Error(`${label}: no usable snapshot`);
}

/**
 * Opens a season database and recovers its state. Returns undefined when neither the main file nor
 * any backup exists; throws when files exist but none is recoverable.
 */
export function recoverSeason(path: string, nowMs: number): SeasonRecovery | undefined {
  const all: { source: SeasonRecovery['source']; file: string }[] = [{ source: 'main', file: path }];
  for (let n = 1; n <= BACKUP_COUNT; n++) all.push({ source: `backup${n}`, file: backupPath(path, n) });
  const candidates = all.filter((c) => existsSync(c.file));
  if (candidates.length === 0) return undefined;
  const warnings: string[] = [];
  for (const candidate of candidates) {
    // Backups are tried on a copy so the backup file itself is never modified.
    const file = candidate.source === 'main' ? path : `${path}.candidate`;
    if (candidate.source !== 'main') {
      rmSync(file, { force: true });
      copyFileSync(candidate.file, file);
    }
    let db: SqlClient | undefined;
    try {
      db = openSeasonDb(file, nowMs);
      const attempt = recoverFrom(db, warnings, candidate.source);
      if (candidate.source !== 'main') {
        db.close();
        db = undefined;
        quarantine(path, nowMs);
        renameSync(file, path);
        db = openSeasonDb(path, nowMs);
      }
      const store = SeasonStore.wrap(path, db);
      return { store, state: attempt.state, source: candidate.source, replayedCommands: attempt.replayed, warnings };
    } catch (error) {
      warnings.push(`${candidate.source}: ${error instanceof Error ? error.message : String(error)}`);
      db?.close();
      if (candidate.source !== 'main') rmSync(file, { force: true });
    }
  }
  throw new Error(`Season database ${path} is not recoverable: ${warnings.join('; ')}`);
}

/** Moves an unreadable main database (and its WAL files) aside, keeping it for inspection. */
function quarantine(path: string, nowMs: number): void {
  for (const suffix of ['', '-wal', '-shm']) {
    if (existsSync(path + suffix)) renameSync(path + suffix, `${path}.corrupt-${nowMs}${suffix}`);
  }
}

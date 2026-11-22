/**
 * Thin synchronous wrapper over the built-in `node:sqlite` DatabaseSync.
 *
 * - `openDatabase(path)` applies the durability pragmas: WAL for files, `synchronous=FULL`,
 *   `foreign_keys=ON`, `busy_timeout`.
 * - `transaction(fn)` runs `fn` inside BEGIN IMMEDIATE ... COMMIT and rolls back when `fn` throws.
 *   Nested calls are allowed: an inner call becomes a SAVEPOINT, so an inner failure rolls back
 *   only the inner work and rethrows; the outer transaction decides whether to continue.
 *   `fn` must be synchronous: a Promise result is rejected (and rolled back) because the
 *   transaction would otherwise commit before the promise settles.
 * - Statements are prepared once per SQL text and cached.
 *
 * Money columns are INTEGER; values read back are JS numbers (safe integers).
 */
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { backup, DatabaseSync } from 'node:sqlite';
import type { StatementSync } from 'node:sqlite';

export type SqlParam = null | number | bigint | string | Uint8Array;

export interface RunResult {
  readonly changes: number;
  readonly lastInsertRowid: number | bigint;
}

export interface SqlClient {
  readonly path: string;
  /** Executes one or more statements without parameters (DDL, scripts). */
  exec(sql: string): void;
  /** Executes one statement with positional parameters. */
  run(sql: string, ...params: SqlParam[]): RunResult;
  /** First row of a query, or undefined. */
  get<T extends object = Record<string, SqlParam>>(sql: string, ...params: SqlParam[]): T | undefined;
  /** All rows of a query. */
  all<T extends object = Record<string, SqlParam>>(sql: string, ...params: SqlParam[]): T[];
  /** Runs `fn` atomically; see the module comment for nesting rules. */
  transaction<T>(fn: () => T): T;
  inTransaction(): boolean;
  /** Writes a consistent copy of the live database with the SQLite online backup API. */
  backupTo(destination: string): Promise<void>;
  close(): void;
}

export interface OpenOptions {
  /** Milliseconds to wait on a locked database. Default 5000. */
  readonly busyTimeoutMs?: number;
}

export function openDatabase(path: string, options: OpenOptions = {}): SqlClient {
  const inMemory = path === ':memory:';
  if (!inMemory) mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  const busyTimeoutMs = options.busyTimeoutMs ?? 5000;

  try {
    db.exec(`PRAGMA busy_timeout = ${Math.trunc(busyTimeoutMs)}`);
    if (!inMemory) db.exec('PRAGMA journal_mode = WAL');
    db.exec('PRAGMA synchronous = FULL');
    db.exec('PRAGMA foreign_keys = ON');
  } catch (error) {
    // A file that is not a database fails on the first pragma; release the handle so it can be moved.
    db.close();
    throw error;
  }

  const cache = new Map<string, StatementSync>();
  const prepare = (sql: string): StatementSync => {
    let statement = cache.get(sql);
    if (statement === undefined) {
      statement = db.prepare(sql);
      cache.set(sql, statement);
    }
    return statement;
  };

  let depth = 0;
  let savepointCounter = 0;

  const client: SqlClient = {
    path,
    exec: (sql) => {
      db.exec(sql);
    },
    run: (sql, ...params) => {
      const result = prepare(sql).run(...params);
      return { changes: Number(result.changes), lastInsertRowid: result.lastInsertRowid };
    },
    get: <T extends object>(sql: string, ...params: SqlParam[]) => prepare(sql).get(...params) as T | undefined,
    all: <T extends object>(sql: string, ...params: SqlParam[]) => prepare(sql).all(...params) as T[],
    transaction: <T>(fn: () => T): T => {
      const outermost = depth === 0;
      const savepoint = `sp_${(savepointCounter += 1)}`;
      db.exec(outermost ? 'BEGIN IMMEDIATE' : `SAVEPOINT ${savepoint}`);
      depth += 1;
      let result: T;
      try {
        result = fn();
        if (typeof (result as { then?: unknown } | null)?.then === 'function') {
          throw new Error('transaction(fn): fn must be synchronous and must not return a Promise');
        }
      } catch (error) {
        depth -= 1;
        if (outermost) {
          db.exec('ROLLBACK');
        } else {
          db.exec(`ROLLBACK TO ${savepoint}`);
          db.exec(`RELEASE ${savepoint}`);
        }
        throw error;
      }
      depth -= 1;
      try {
        db.exec(outermost ? 'COMMIT' : `RELEASE ${savepoint}`);
      } catch (error) {
        // A failed COMMIT (for example a deferred constraint) leaves the transaction open.
        if (outermost) db.exec('ROLLBACK');
        throw error;
      }
      return result;
    },
    inTransaction: () => depth > 0,
    backupTo: async (destination) => {
      mkdirSync(dirname(destination), { recursive: true });
      await backup(db, destination);
    },
    close: () => {
      cache.clear();
      db.close();
    },
  };
  return client;
}

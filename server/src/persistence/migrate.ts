/**
 * Ordered SQL migrations.
 *
 * A migrations folder holds files named `<id>_<name>.sql` (for example `0001_initial.sql`).
 * Files are applied in numeric id order, each in its own transaction together with its row in
 * `schema_migrations` (id, name, checksum, applied_at_ms). Already applied migrations are skipped;
 * if an applied migration's file content changed (checksum differs, line endings normalized) or
 * disappeared, the run is refused with a `MigrationError`. Migrations are never edited after release:
 * schema changes are new files.
 *
 * The clock is not read here: the caller passes `appliedAtMs`.
 */
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { SqlClient } from './sql-client.ts';

export const GLOBAL_MIGRATIONS_DIR = fileURLToPath(new URL('./migrations/global/', import.meta.url));
export const SEASON_MIGRATIONS_DIR = fileURLToPath(new URL('./migrations/season/', import.meta.url));

export type MigrationErrorCode = 'CHECKSUM_MISMATCH' | 'MISSING_MIGRATION' | 'BAD_FILE_NAME' | 'DUPLICATE_ID';

export class MigrationError extends Error {
  readonly code: MigrationErrorCode;

  constructor(code: MigrationErrorCode, message: string) {
    super(message);
    this.name = 'MigrationError';
    this.code = code;
  }
}

export interface MigrationFile {
  readonly id: number;
  readonly name: string;
  readonly fileName: string;
  readonly sql: string;
  readonly checksum: string;
}

export interface MigrationReport {
  /** Ids applied by this run, in order. */
  readonly applied: readonly number[];
  /** Ids that were already applied. */
  readonly skipped: readonly number[];
}

interface AppliedRow {
  id: number;
  name: string;
  checksum: string;
}

export function checksumOf(sql: string): string {
  return createHash('sha256').update(sql.replace(/\r\n/g, '\n'), 'utf8').digest('hex');
}

/** Reads and orders the `*.sql` files of a folder. */
export function loadMigrations(folder: string): MigrationFile[] {
  const files: MigrationFile[] = [];
  const seen = new Set<number>();
  for (const fileName of readdirSync(folder).filter((f) => f.endsWith('.sql')).sort()) {
    const match = /^(\d+)_([a-z0-9_]+)\.sql$/.exec(fileName);
    if (match === null) {
      throw new MigrationError('BAD_FILE_NAME', `Migration file name must look like 0001_name.sql: ${fileName}`);
    }
    const id = Number(match[1]);
    if (seen.has(id)) throw new MigrationError('DUPLICATE_ID', `Two migrations share id ${id}`);
    seen.add(id);
    const sql = readFileSync(join(folder, fileName), 'utf8');
    files.push({ id, name: match[2] as string, fileName, sql, checksum: checksumOf(sql) });
  }
  return files.sort((a, b) => a.id - b.id);
}

export function applyMigrations(db: SqlClient, folder: string, appliedAtMs: number): MigrationReport {
  if (!Number.isSafeInteger(appliedAtMs) || appliedAtMs < 0) {
    throw new RangeError('appliedAtMs must be a non-negative safe integer');
  }
  db.exec(`CREATE TABLE IF NOT EXISTS schema_migrations (
    id INTEGER PRIMARY KEY CHECK (id > 0),
    name TEXT NOT NULL,
    checksum TEXT NOT NULL,
    applied_at_ms INTEGER NOT NULL CHECK (applied_at_ms >= 0)
  ) STRICT`);

  const files = loadMigrations(folder);
  const applied = new Map(
    db.all<AppliedRow>('SELECT id, name, checksum FROM schema_migrations ORDER BY id').map((row) => [row.id, row]),
  );

  const fileIds = new Set(files.map((file) => file.id));
  for (const row of applied.values()) {
    if (!fileIds.has(row.id)) {
      throw new MigrationError('MISSING_MIGRATION', `Applied migration ${row.id} (${row.name}) is missing from ${folder}`);
    }
  }

  const done: number[] = [];
  const skipped: number[] = [];
  for (const file of files) {
    const previous = applied.get(file.id);
    if (previous !== undefined) {
      if (previous.checksum !== file.checksum) {
        throw new MigrationError(
          'CHECKSUM_MISMATCH',
          `Migration ${file.id} (${file.name}) changed after it was applied; add a new migration instead`,
        );
      }
      skipped.push(file.id);
      continue;
    }
    db.transaction(() => {
      db.exec(file.sql);
      db.run(
        'INSERT INTO schema_migrations (id, name, checksum, applied_at_ms) VALUES (?, ?, ?, ?)',
        file.id,
        file.name,
        file.checksum,
        appliedAtMs,
      );
    });
    done.push(file.id);
  }
  return { applied: done, skipped };
}

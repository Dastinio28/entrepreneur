import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import {
  GLOBAL_MIGRATIONS_DIR,
  MigrationError,
  SEASON_MIGRATIONS_DIR,
  applyMigrations,
  checksumOf,
  loadMigrations,
} from '../../server/src/persistence/migrate.ts';
import { openDatabase } from '../../server/src/persistence/sql-client.ts';
import type { SqlClient } from '../../server/src/persistence/sql-client.ts';

const NOW = 1_700_000_000_000;
const opened: SqlClient[] = [];
const tempDirs: string[] = [];

function memoryDb(): SqlClient {
  const db = openDatabase(':memory:');
  opened.push(db);
  return db;
}

function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-migrations-'));
  tempDirs.push(dir);
  return dir;
}

afterEach(() => {
  for (const db of opened.splice(0)) db.close();
  for (const dir of tempDirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function tableNames(db: SqlClient): string[] {
  return db
    .all<{ name: string }>("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
    .map((row) => row.name);
}

function throwsMessage(fn: () => unknown): string {
  try {
    fn();
  } catch (error) {
    return error instanceof Error ? error.message : String(error);
  }
  return '';
}

describe('global migrations', () => {
  it('create the expected tables', () => {
    const db = memoryDb();
    const report = applyMigrations(db, GLOBAL_MIGRATIONS_DIR, NOW);
    expect(report).toEqual({ applied: [1, 2, 3, 4], skipped: [] });
    expect(tableNames(db)).toEqual([
      'account_seats',
      'achievements',
      'local_accounts',
      'player_profiles',
      'player_stats',
      'schema_migrations',
      'season_archive',
      'season_participants',
      'season_results',
      'seasons',
      'server_meta',
      'sessions',
      'social_lists',
      'users',
    ]);
  });

  it('record id, name, checksum and the supplied applied time', () => {
    const db = memoryDb();
    applyMigrations(db, GLOBAL_MIGRATIONS_DIR, NOW);
    const [row] = db.all<{ id: number; name: string; checksum: string; applied_at_ms: number }>(
      'SELECT id, name, checksum, applied_at_ms FROM schema_migrations',
    );
    const file = loadMigrations(GLOBAL_MIGRATIONS_DIR)[0];
    expect(row).toEqual({ id: 1, name: 'initial', checksum: file?.checksum, applied_at_ms: NOW });
    expect(loadMigrations(GLOBAL_MIGRATIONS_DIR).map((f) => f.name)).toEqual(['initial', 'local_server', 'accounts', 'social_lists']);
  });

  it('enforce foreign keys, uniqueness and seat rules', () => {
    const db = memoryDb();
    applyMigrations(db, GLOBAL_MIGRATIONS_DIR, NOW);
    db.run("INSERT INTO users (id, email, password_hash, display_name, created_at_ms) VALUES ('u1', 'A@Example.test', 'h', 'Ada', 1)");
    expect(() =>
      db.run("INSERT INTO users (id, email, password_hash, display_name, created_at_ms) VALUES ('u2', 'a@example.test', 'h', 'Bob', 1)"),
    ).toThrow(); // e-mail is unique, case-insensitive
    expect(() =>
      db.run("INSERT INTO sessions (token_hash, user_id, created_at_ms, expires_at_ms, last_seen_at_ms) VALUES ('t', 'missing', 1, 5, 1)"),
    ).toThrow(); // foreign key
    expect(() =>
      db.run(
        "INSERT INTO seasons (id, name, preset_id, status, seed, ruleset_version, end_tick, ms_per_tick, created_at_ms, db_file) VALUES ('s1', 'S', 'standard', 'bogus', 'x', '1', 17280, 150000, 1, 's1.sqlite')",
      ),
    ).toThrow(); // status check
    db.run(
      "INSERT INTO seasons (id, name, preset_id, status, seed, ruleset_version, end_tick, ms_per_tick, created_at_ms, db_file) VALUES ('s1', 'S', 'standard', 'open', 'x', '1', 17280, 150000, 1, 's1.sqlite')",
    );
    expect(() =>
      db.run("INSERT INTO season_participants (season_id, participant_id, kind, user_id, display_name, person_entity_id) VALUES ('s1', 'p1', 'ai', 'u1', 'X', 'person_1')"),
    ).toThrow(); // an AI seat cannot carry a user
    db.run("INSERT INTO season_participants (season_id, participant_id, kind, user_id, display_name, person_entity_id) VALUES ('s1', 'p1', 'human', 'u1', 'Ada', 'person_1')");
    expect(() =>
      db.run("INSERT INTO season_participants (season_id, participant_id, kind, user_id, display_name, person_entity_id) VALUES ('s1', 'p2', 'human', 'u1', 'Ada again', 'person_2')"),
    ).toThrow(); // one seat per user per season
  });
});

describe('season migrations', () => {
  const SEASON_TABLES = [
    'commands',
    'companies',
    'employees',
    'entities',
    'events_log',
    'journal_entries',
    'journal_lines',
    'products',
    'rankings_daily',
    'schema_migrations',
    'season_meta',
    'segment_states',
    'snapshots',
  ];

  function seasonDb(): SqlClient {
    const db = memoryDb();
    applyMigrations(db, SEASON_MIGRATIONS_DIR, NOW);
    db.run("INSERT INTO entities (id, kind, created_tick) VALUES ('person_1', 'person', 0), ('company_1', 'company', 0)");
    db.run("INSERT INTO journal_entries (number, id, tick, type, memo) VALUES (1, 'je_1', 0, 'SEASON_ENDOWMENT', 'm')");
    return db;
  }

  it('create the expected tables', () => {
    const db = memoryDb();
    expect(applyMigrations(db, SEASON_MIGRATIONS_DIR, NOW)).toEqual({ applied: [1, 2], skipped: [] });
    expect(tableNames(db)).toEqual(SEASON_TABLES);
  });

  it('reject a journal line with both debit and credit', () => {
    const db = seasonDb();
    expect(() =>
      db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 0, 'person_1', 1000, 100, 100)"),
    ).toThrow(/CHECK/i);
  });

  it('reject a zero line, a negative amount and a float amount', () => {
    const db = seasonDb();
    const insert = (debit: string, credit: string): void => {
      db.run(
        `INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 0, 'person_1', 1000, ${debit}, ${credit})`,
      );
    };
    expect(() => insert('0', '0')).toThrow(/CHECK/i);
    expect(() => insert('-5', '0')).toThrow(/CHECK/i);
    expect(() => insert('0', '-5')).toThrow(/CHECK/i);
    expect(() => insert('10.5', '0')).toThrow(); // STRICT table: INTEGER column rejects a real
  });

  it('accept valid lines and enforce foreign keys', () => {
    const db = seasonDb();
    db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 0, 'person_1', 1000, 100, 0)");
    db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 1, 'person_1', 3900, 0, 100)");
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM journal_lines')?.n).toBe(2);
    expect(() =>
      db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 2, 'ghost', 1000, 100, 0)"),
    ).toThrow(/FOREIGN KEY/i);
    expect(() =>
      db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (9, 0, 'person_1', 1000, 100, 0)"),
    ).toThrow(/FOREIGN KEY/i);
  });

  it('keep the journal append-only', () => {
    const db = seasonDb();
    db.run("INSERT INTO journal_lines (entry_number, line_no, entity_id, account_code, debit_cents, credit_cents) VALUES (1, 0, 'person_1', 1000, 100, 0)");
    expect(throwsMessage(() => db.run('UPDATE journal_lines SET debit_cents = 5'))).toMatch(/immutable/);
    expect(throwsMessage(() => db.run('DELETE FROM journal_lines'))).toMatch(/immutable/);
    expect(throwsMessage(() => db.run("UPDATE journal_entries SET memo = 'x'"))).toMatch(/immutable/);
    expect(throwsMessage(() => db.run('DELETE FROM journal_entries'))).toMatch(/immutable/);
  });

  it('require entry ids to follow their number', () => {
    const db = seasonDb();
    expect(() => db.run("INSERT INTO journal_entries (number, id, tick, type, memo) VALUES (2, 'je_7', 0, 'SEASON_ENDOWMENT', 'm')")).toThrow(/CHECK/i);
  });

  it('make a command id unique per participant only', () => {
    const db = seasonDb();
    const insert = (sequence: number, participant: string, id: string): void => {
      db.run(
        "INSERT INTO commands (sequence, id, participant_id, source, type, payload_json, applied_after_tick, status, received_at_ms) VALUES (?, ?, ?, 'human', 'CREATE_COMPANY', '{}', 0, 'accepted', 1)",
        sequence,
        id,
        participant,
      );
    };
    insert(1, 'p1', 'cmd-a');
    insert(2, 'p2', 'cmd-a'); // same id, different participant: allowed
    expect(() => insert(3, 'p1', 'cmd-a')).toThrow(/UNIQUE/i);
    expect(() =>
      db.run(
        "INSERT INTO commands (sequence, id, participant_id, source, type, payload_json, applied_after_tick, status, received_at_ms) VALUES (4, 'x', 'p1', 'human', 'CREATE_COMPANY', 'not json', 0, 'accepted', 1)",
      ),
    ).toThrow(/CHECK/i);
  });

  it('constrain projection money and quality columns', () => {
    const db = seasonDb();
    db.run("INSERT INTO companies (id, name, founder_entity_id, industry_id, status, founded_tick, shares_outstanding, cap_table_json) VALUES ('company_1', 'Acme Cloud', 'person_1', 'saas', 'active', 0, 1000000, '[]')");
    const product = (price: number, quality: number): void => {
      db.run(
        "INSERT INTO products (id, company_id, name, status, quality_points, development_points_milli, price_cents, target_segment_ids_json) VALUES ('product_1', 'company_1', 'P', 'live', ?, 0, ?, '[]')",
        quality,
        price,
      );
    };
    expect(() => product(-1, 100)).toThrow(/CHECK/i);
    expect(() => product(1900, 1001)).toThrow(/CHECK/i);
    product(1900, 500);
    expect(db.get<{ price_cents: number }>('SELECT price_cents FROM products')?.price_cents).toBe(1900);
  });
});

describe('applyMigrations', () => {
  it('is a no-op when run again', () => {
    const db = memoryDb();
    applyMigrations(db, GLOBAL_MIGRATIONS_DIR, NOW);
    const second = applyMigrations(db, GLOBAL_MIGRATIONS_DIR, NOW + 1000);
    expect(second).toEqual({ applied: [], skipped: [1, 2, 3, 4] });
    const rows = db.all<{ applied_at_ms: number }>('SELECT applied_at_ms FROM schema_migrations');
    expect(rows).toEqual([{ applied_at_ms: NOW }, { applied_at_ms: NOW }, { applied_at_ms: NOW }, { applied_at_ms: NOW }]);
  });

  it('applies new migrations after existing ones, each in its own transaction', () => {
    const dir = tempDir();
    writeFileSync(join(dir, '0001_first.sql'), 'CREATE TABLE a (id INTEGER PRIMARY KEY) STRICT;\n');
    const db = memoryDb();
    expect(applyMigrations(db, dir, NOW)).toEqual({ applied: [1], skipped: [] });
    writeFileSync(join(dir, '0002_second.sql'), 'CREATE TABLE b (id INTEGER PRIMARY KEY) STRICT;\n');
    expect(applyMigrations(db, dir, NOW + 5)).toEqual({ applied: [2], skipped: [1] });
    expect(tableNames(db)).toEqual(['a', 'b', 'schema_migrations']);
  });

  it('rolls back a failing migration entirely and leaves it unrecorded', () => {
    const dir = tempDir();
    writeFileSync(join(dir, '0001_ok.sql'), 'CREATE TABLE a (id INTEGER PRIMARY KEY) STRICT;\n');
    writeFileSync(join(dir, '0002_broken.sql'), 'CREATE TABLE b (id INTEGER PRIMARY KEY) STRICT;\nCREATE TABLE b (id INTEGER) STRICT;\n');
    const db = memoryDb();
    expect(() => applyMigrations(db, dir, NOW)).toThrow();
    expect(tableNames(db)).toEqual(['a', 'schema_migrations']); // table b was rolled back
    expect(db.all('SELECT id FROM schema_migrations')).toEqual([{ id: 1 }]);
    expect(db.inTransaction()).toBe(false);
  });

  it('detects a changed checksum', () => {
    const dir = tempDir();
    const file = join(dir, '0001_first.sql');
    writeFileSync(file, 'CREATE TABLE a (id INTEGER PRIMARY KEY) STRICT;\n');
    const db = memoryDb();
    applyMigrations(db, dir, NOW);
    writeFileSync(file, 'CREATE TABLE a (id INTEGER PRIMARY KEY, extra TEXT) STRICT;\n');
    try {
      applyMigrations(db, dir, NOW + 1);
      expect.unreachable('should have refused a changed migration');
    } catch (error) {
      expect(error).toBeInstanceOf(MigrationError);
      expect((error as MigrationError).code).toBe('CHECKSUM_MISMATCH');
    }
  });

  it('ignores line-ending differences in the checksum', () => {
    expect(checksumOf('a\r\nb\r\n')).toBe(checksumOf('a\nb\n'));
    expect(checksumOf('a\nb\n')).not.toBe(checksumOf('a\nc\n'));
  });

  it('detects an applied migration that disappeared and bad file names', () => {
    const dir = tempDir();
    writeFileSync(join(dir, '0001_first.sql'), 'CREATE TABLE a (id INTEGER PRIMARY KEY) STRICT;\n');
    writeFileSync(join(dir, '0002_second.sql'), 'CREATE TABLE b (id INTEGER PRIMARY KEY) STRICT;\n');
    const db = memoryDb();
    applyMigrations(db, dir, NOW);

    const smaller = tempDir();
    writeFileSync(join(smaller, '0001_first.sql'), 'CREATE TABLE a (id INTEGER PRIMARY KEY) STRICT;\n');
    expect(() => applyMigrations(db, smaller, NOW)).toThrow(MigrationError);

    const bad = tempDir();
    writeFileSync(join(bad, 'first.sql'), 'SELECT 1;');
    expect(() => loadMigrations(bad)).toThrow(MigrationError);

    const dup = tempDir();
    writeFileSync(join(dup, '0001_a.sql'), 'SELECT 1;');
    writeFileSync(join(dup, '0001_b.sql'), 'SELECT 1;');
    expect(() => loadMigrations(dup)).toThrow(MigrationError);
  });

  it('rejects an invalid applied time', () => {
    expect(() => applyMigrations(memoryDb(), GLOBAL_MIGRATIONS_DIR, -1)).toThrow(RangeError);
    expect(() => applyMigrations(memoryDb(), GLOBAL_MIGRATIONS_DIR, 1.5)).toThrow(RangeError);
  });
});

describe('sql client', () => {
  it('commits on success and rolls back on error', () => {
    const db = memoryDb();
    db.exec('CREATE TABLE t (v INTEGER NOT NULL) STRICT');
    db.transaction(() => db.run('INSERT INTO t (v) VALUES (1)'));
    expect(() =>
      db.transaction(() => {
        db.run('INSERT INTO t (v) VALUES (2)');
        throw new Error('boom');
      }),
    ).toThrow('boom');
    expect(db.all('SELECT v FROM t')).toEqual([{ v: 1 }]);
  });

  it('nests with savepoints: an inner failure only undoes the inner work', () => {
    const db = memoryDb();
    db.exec('CREATE TABLE t (v INTEGER NOT NULL) STRICT');
    db.transaction(() => {
      db.run('INSERT INTO t (v) VALUES (1)');
      expect(() =>
        db.transaction(() => {
          db.run('INSERT INTO t (v) VALUES (2)');
          throw new Error('inner');
        }),
      ).toThrow('inner');
      db.transaction(() => db.run('INSERT INTO t (v) VALUES (3)'));
      expect(db.inTransaction()).toBe(true);
    });
    expect(db.inTransaction()).toBe(false);
    expect(db.all('SELECT v FROM t ORDER BY v')).toEqual([{ v: 1 }, { v: 3 }]);
  });

  it('rejects asynchronous transaction bodies and rolls back', () => {
    const db = memoryDb();
    db.exec('CREATE TABLE t (v INTEGER NOT NULL) STRICT');
    expect(() =>
      db.transaction(() => {
        db.run('INSERT INTO t (v) VALUES (1)');
        return Promise.resolve(1);
      }),
    ).toThrow(/synchronous/);
    expect(db.all('SELECT v FROM t')).toEqual([]);
  });

  it('turns on foreign keys, and WAL with synchronous=FULL for files', () => {
    const memory = memoryDb();
    expect(memory.get<{ foreign_keys: number }>('PRAGMA foreign_keys')?.foreign_keys).toBe(1);

    const dir = tempDir();
    mkdirSync(join(dir, 'nested'), { recursive: true });
    const file = openDatabase(join(dir, 'nested', 'deeper', 'test.sqlite'));
    opened.push(file);
    expect(file.get<{ journal_mode: string }>('PRAGMA journal_mode')?.journal_mode).toBe('wal');
    expect(file.get<{ synchronous: number }>('PRAGMA synchronous')?.synchronous).toBe(2); // FULL
    expect(file.get<{ foreign_keys: number }>('PRAGMA foreign_keys')?.foreign_keys).toBe(1);
    expect(file.get<{ timeout: number }>('PRAGMA busy_timeout')?.timeout).toBe(5000);
  });

  it('reads exact integers back', () => {
    const db = memoryDb();
    db.exec('CREATE TABLE t (v INTEGER NOT NULL) STRICT');
    db.run('INSERT INTO t (v) VALUES (?)', Number.MAX_SAFE_INTEGER);
    expect(db.get<{ v: number }>('SELECT v FROM t')?.v).toBe(Number.MAX_SAFE_INTEGER);
    expect(db.get('SELECT v FROM t WHERE v < 0')).toBeUndefined();
  });
});

/**
 * Global database (`global.sqlite`): server counters, the local seat accounts of each season and the
 * archive of finished seasons. Also imports the JSON files of the first local server once.
 */
import { createHash, timingSafeEqual } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, renameSync } from 'node:fs';
import { join } from 'node:path';
import type { SeasonState } from '../simulation/season/state.ts';
import { deserializeLegacySeason } from './legacy-json.ts';
import { applyMigrations, GLOBAL_MIGRATIONS_DIR } from './migrate.ts';
import { openDatabase } from './sql-client.ts';
import type { SqlClient } from './sql-client.ts';

export interface LocalAccount {
  readonly participantId: string;
  readonly name: string;
  readonly secretHash: string;
}

export interface ArchivedSeason {
  readonly seasonId: string;
  readonly endedDay: number;
  readonly rankings: unknown[];
  readonly secondary: unknown;
}

export function hashSecret(secret: string): string {
  return createHash('sha256').update(secret).digest('hex');
}

export function secretMatches(account: LocalAccount, secret: string): boolean {
  const a = Buffer.from(account.secretHash, 'hex');
  const b = Buffer.from(hashSecret(secret), 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}

export class GlobalStore {
  readonly db: SqlClient;

  constructor(path: string, nowMs: number) {
    this.db = openDatabase(path);
    applyMigrations(this.db, GLOBAL_MIGRATIONS_DIR, nowMs);
  }

  getMeta(key: string): string | undefined {
    return this.db.get<{ value: string }>('SELECT value FROM server_meta WHERE key = ?', key)?.value;
  }

  setMeta(key: string, value: string): void {
    this.db.run('INSERT OR REPLACE INTO server_meta (key, value) VALUES (?, ?)', key, value);
  }

  /** Next season number: 1, 2, 3... persisted so ids never repeat after a restart. */
  nextSeasonNumber(): number {
    const n = this.seasonCounter() + 1;
    this.setMeta('season_counter', String(n));
    return n;
  }

  seasonCounter(): number {
    return Number(this.getMeta('season_counter') ?? '0');
  }

  accounts(seasonId: string): LocalAccount[] {
    return this.db
      .all<{ participant_id: string; name: string; secret_hash: string }>('SELECT participant_id, name, secret_hash FROM local_accounts WHERE season_id = ? ORDER BY participant_id', seasonId)
      .map((r) => ({ participantId: r.participant_id, name: r.name, secretHash: r.secret_hash }));
  }

  addAccount(seasonId: string, account: LocalAccount, nowMs: number): void {
    this.db.run(
      'INSERT INTO local_accounts (season_id, participant_id, name, secret_hash, created_at_ms) VALUES (?, ?, ?, ?, ?)',
      seasonId,
      account.participantId,
      account.name,
      account.secretHash,
      nowMs,
    );
  }

  archiveSeason(season: ArchivedSeason, nowMs: number): void {
    this.db.run(
      'INSERT OR REPLACE INTO season_archive (season_id, ended_day, rankings_json, secondary_json, archived_at_ms) VALUES (?, ?, ?, ?, ?)',
      season.seasonId,
      season.endedDay,
      JSON.stringify(season.rankings),
      JSON.stringify(season.secondary),
      nowMs,
    );
  }

  archivedSeasons(): ArchivedSeason[] {
    return this.db
      .all<{ season_id: string; ended_day: number; rankings_json: string; secondary_json: string }>(
        'SELECT season_id, ended_day, rankings_json, secondary_json FROM season_archive ORDER BY archived_at_ms, season_id',
      )
      .map((r) => ({ seasonId: r.season_id, endedDay: r.ended_day, rankings: JSON.parse(r.rankings_json) as unknown[], secondary: JSON.parse(r.secondary_json) as unknown }));
  }

  close(): void {
    this.db.close();
  }
}

export interface LegacyImport {
  /** The running season of the old `season.json`, or undefined when it was absent or finished. */
  readonly season: SeasonState | undefined;
  readonly imported: readonly string[];
}

/**
 * One-time import of the first server's JSON files (`registry.json`, `season.json`, `archive/*.json`).
 * Files are renamed to `*.imported` afterwards, never deleted. The running season is returned so the
 * caller can create its SQLite database; accounts, the season counter and the archive go to the global store.
 */
export function importLegacyJson(dataDir: string, global: GlobalStore, nowMs: number): LegacyImport {
  const imported: string[] = [];
  const toRename: string[] = [];
  const registryPath = join(dataDir, 'registry.json');
  const seasonPath = join(dataDir, 'season.json');
  const archiveDir = join(dataDir, 'archive');
  let season: SeasonState | undefined;
  let registry: { seasonCounter?: number; accounts?: LocalAccount[] } | undefined;
  if (existsSync(registryPath)) registry = JSON.parse(readFileSync(registryPath, 'utf8')) as typeof registry;
  if (existsSync(seasonPath)) {
    try {
      const loaded = deserializeLegacySeason(readFileSync(seasonPath, 'utf8'));
      if (loaded.status === 'running') season = loaded;
    } catch {
      // An unreadable legacy save is left in place for inspection and the server starts a fresh season.
    }
  }
  global.db.transaction(() => {
    if (registry !== undefined) {
      global.setMeta('season_counter', String(Math.max(global.seasonCounter(), registry.seasonCounter ?? 0)));
      if (season !== undefined) for (const a of registry.accounts ?? []) global.addAccount(season.seasonId, a, nowMs);
    }
    if (existsSync(archiveDir)) {
      for (const file of readdirSync(archiveDir).filter((f) => f.endsWith('.json'))) {
        const a = JSON.parse(readFileSync(join(archiveDir, file), 'utf8')) as ArchivedSeason;
        global.archiveSeason(a, nowMs);
        toRename.push(join(archiveDir, file));
      }
    }
  });
  for (const p of [registryPath, ...(season !== undefined ? [seasonPath] : []), ...toRename]) {
    if (existsSync(p)) {
      renameSync(p, `${p}.imported`);
      imported.push(p.slice(dataDir.length + 1));
    }
  }
  return { season, imported };
}

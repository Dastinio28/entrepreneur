/**
 * Block and mute lists (MULTIPLAYER 14), persisted per season seat in the global database
 * (`social_lists`, migration 0004) and cached in memory. A block hides chat and emotes both ways and
 * refuses social commands from the blocked founder; a mute only hides their chat.
 */
import type { SqlClient } from '../../persistence/sql-client.ts';

export type ListKind = 'block' | 'mute';

export class SocialLists {
  private readonly db: SqlClient;
  private readonly now: () => number;
  private seasonId: string;
  private cache = new Map<string, Set<string>>();

  constructor(db: SqlClient, seasonId: string, now: () => number = Date.now) {
    this.db = db;
    this.seasonId = seasonId;
    this.now = now;
    this.load();
  }

  private key(owner: string, kind: ListKind): string {
    return `${kind}:${owner}`;
  }

  private load(): void {
    this.cache.clear();
    const rows = this.db.all<{ owner_id: string; target_id: string; kind: ListKind }>('SELECT owner_id, target_id, kind FROM social_lists WHERE season_id = ?', this.seasonId);
    for (const r of rows) this.setOf(r.owner_id, r.kind).add(r.target_id);
  }

  private setOf(owner: string, kind: ListKind): Set<string> {
    const k = this.key(owner, kind);
    let s = this.cache.get(k);
    if (s === undefined) {
      s = new Set();
      this.cache.set(k, s);
    }
    return s;
  }

  /** A new season starts with empty lists. */
  switchSeason(seasonId: string): void {
    this.seasonId = seasonId;
    this.load();
  }

  set(owner: string, target: string, kind: ListKind, on: boolean): void {
    if (on) {
      this.db.run('INSERT OR IGNORE INTO social_lists (season_id, owner_id, target_id, kind, created_at_ms) VALUES (?, ?, ?, ?, ?)', this.seasonId, owner, target, kind, this.now());
      this.setOf(owner, kind).add(target);
    } else {
      this.db.run('DELETE FROM social_lists WHERE season_id = ? AND owner_id = ? AND target_id = ? AND kind = ?', this.seasonId, owner, target, kind);
      this.setOf(owner, kind).delete(target);
    }
  }

  list(owner: string, kind: ListKind): string[] {
    return [...this.setOf(owner, kind)].sort();
  }

  has(owner: string, target: string, kind: ListKind): boolean {
    return this.cache.get(this.key(owner, kind))?.has(target) ?? false;
  }

  /** Either side blocked the other. */
  blockedEitherWay(a: string, b: string): boolean {
    return this.has(a, b, 'block') || this.has(b, a, 'block');
  }

  /** Whether `receiver` should get chat from `sender` (no block either way, sender not muted). */
  hearsChatFrom(receiver: string, sender: string): boolean {
    return !this.blockedEitherWay(receiver, sender) && !this.has(receiver, sender, 'mute');
  }
}

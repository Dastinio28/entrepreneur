import type { UserId } from './primitives.ts';

export interface UserAccount {
  readonly id: UserId;
  readonly email: string;
  readonly displayName: string;
  readonly createdAtMs: number;
}

export interface PlayerProfile {
  readonly userId: UserId;
  readonly displayName: string;
  /** Cosmetic item ids unlocked by the player. */
  readonly cosmeticIds: readonly string[];
  readonly achievementIds: readonly string[];
}

export interface PlayerStats {
  readonly userId: UserId;
  readonly seasonsPlayed: number;
  readonly seasonsWon: number;
  readonly bestRank: number | null;
  readonly bestScore: number | null;
}

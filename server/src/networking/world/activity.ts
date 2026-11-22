/**
 * Founder activity derived from live presence (MULTIPLAYER 13). Never trusted from the client: the
 * server derives it from where the avatar is and what furniture it uses, then writes changes into the
 * season as system FOUNDER_ACTIVITY commands so replays stay deterministic.
 */
import type { FounderActivity } from '../../simulation/season/state.ts';
import { placeAt } from '../../simulation/world/world-data.ts';

export interface PresenceFacts {
  readonly online: boolean;
  readonly at: '' | 'desk' | 'bed';
  readonly x: number;
  readonly z: number;
  /** Moved during the last couple of seconds. */
  readonly moving: boolean;
  readonly inBurnout: boolean;
  /** A friend or acquaintance stands within the chat radius. */
  readonly nearFriend: boolean;
}

export interface DerivedActivity {
  readonly activity: FounderActivity;
  readonly placeId: string | null;
}

const PLACE_ACTIVITY: Readonly<Record<string, FounderActivity>> = {
  coworking: 'working',
  client_meeting: 'working',
  gym: 'gym',
  park: 'park',
  cafe: 'cafe',
};

export function deriveActivity(f: PresenceFacts): DerivedActivity {
  if (!f.online) return { activity: 'sleeping', placeId: null };
  if (f.inBurnout) return { activity: 'burnout', placeId: null };
  if (f.at === 'bed') return { activity: 'sleeping', placeId: null };
  if (f.at === 'desk') return { activity: 'working', placeId: null };
  const place = placeAt(f.x, f.z);
  const placeId = place?.id ?? null;
  const fixed = place === undefined ? undefined : PLACE_ACTIVITY[place.kind];
  if (fixed !== undefined) return { activity: fixed, placeId };
  if (f.nearFriend) return { activity: 'socialising', placeId };
  if (f.moving) return { activity: 'commuting', placeId };
  return { activity: 'idle', placeId };
}

/**
 * Validation of presence samples (MULTIPLAYER 13): map bounds, a speed limit (run speed × tolerance
 * since the last accepted sample), furniture use within 2.5 m of the home desk or bed, and taxi
 * travel from within 6 m of a stand. Pure functions over the city layout.
 */
import { cityLayout, homeOfSlot, inBounds } from '../../simulation/world/world-data.ts';
import type { TaxiStand } from '../../simulation/world/world-data.ts';

export const FURNITURE_RADIUS_M = 2.5;
export const TAXI_RADIUS_M = 6;
/** Distance always allowed between two samples (network jitter, frame timing). */
export const MOVE_SLACK_M = 0.75;
/** A freshly connected player may start anywhere this close to their home. */
export const SPAWN_RADIUS_M = 15;

export interface Point {
  readonly x: number;
  readonly z: number;
}

export type MoveVerdict =
  | { readonly kind: 'accept'; readonly x: number; readonly z: number }
  | { readonly kind: 'clamp'; readonly x: number; readonly z: number; readonly reason: 'speed' }
  | { readonly kind: 'reject'; readonly x: number; readonly z: number; readonly reason: 'out_of_bounds' };

export function maxSpeed(): number {
  const m = cityLayout().movement;
  return m.runSpeed * m.toleranceFactor;
}

/** Checks a move from the last accepted point; a too fast move is clamped along its direction. */
export function checkMove(prev: Point, prevMs: number, next: Point, nowMs: number): MoveVerdict {
  if (!inBounds(next.x, next.z)) return { kind: 'reject', x: prev.x, z: prev.z, reason: 'out_of_bounds' };
  const dt = Math.max(0, nowMs - prevMs) / 1000;
  const allowed = maxSpeed() * dt + MOVE_SLACK_M;
  const dx = next.x - prev.x;
  const dz = next.z - prev.z;
  const dist = Math.hypot(dx, dz);
  if (dist <= allowed) return { kind: 'accept', x: next.x, z: next.z };
  const k = allowed / dist;
  return { kind: 'clamp', x: prev.x + dx * k, z: prev.z + dz * k, reason: 'speed' };
}

/** True when the point is close enough to the home's desk or bed to use it. */
export function nearFurniture(slot: number, at: 'desk' | 'bed', p: Point): boolean {
  const home = homeOfSlot(slot);
  const spot = at === 'desk' ? home.desk : home.bed;
  return Math.hypot(spot.x - p.x, spot.z - p.z) <= FURNITURE_RADIUS_M;
}

export function nearHome(slot: number, p: Point): boolean {
  const home = homeOfSlot(slot);
  return Math.hypot(home.x - p.x, home.z - p.z) <= SPAWN_RADIUS_M;
}

export function standById(id: string): TaxiStand | undefined {
  return cityLayout().taxiStands.find((s) => s.id === id);
}

/** The taxi stand within reach of the point, if any. */
export function standNear(p: Point): TaxiStand | undefined {
  return cityLayout().taxiStands.find((s) => Math.hypot(s.x - p.x, s.z - p.z) <= TAXI_RADIUS_M);
}

/** Where a taxi drops its passenger: just beside the target stand, on the pavement. */
export function dropOffPoint(stand: TaxiStand): Point {
  return { x: stand.x + 1.5, z: stand.z + 1.5 };
}

/**
 * Positions of AI founders in the city (MULTIPLAYER 13): computed by the server from the founder's
 * current activity and the deterministic daily routine, then relayed like player positions. A
 * commuting founder walks from the previous routine anchor to the next one during the hour.
 */
import { aiRoutineAt } from '../../simulation/season/founder-routine.ts';
import type { RoutineSlot } from '../../simulation/season/founder-routine.ts';
import type { FounderState } from '../../simulation/season/state.ts';
import { homeOfSlot, placeById } from '../../simulation/world/world-data.ts';
import type { Point } from './presence-rules.ts';

export type NpcAnim = 'idle' | 'walk' | 'sit' | 'sleep';

export interface NpcPose {
  readonly x: number;
  readonly z: number;
  readonly yaw: number;
  readonly anim: NpcAnim;
}

/** A spot around a place, spread by seat so founders at the same place do not stand on each other. */
function placeSpot(placeId: string, seatIndex: number): Point | undefined {
  const place = placeById(placeId);
  if (place === undefined) return undefined;
  const angle = (seatIndex * 2 * Math.PI) / 8;
  const r = Math.min(place.radius * 0.6, 3);
  return { x: place.x + Math.cos(angle) * r, z: place.z + Math.sin(angle) * r };
}

function anchorOf(slot: Pick<RoutineSlot, 'anchor' | 'placeId'>, seatIndex: number, homeSlot: number): Point {
  const home = homeOfSlot(homeSlot);
  if (slot.anchor === 'bed') return home.bed;
  if (slot.anchor === 'desk') return home.desk;
  if (slot.anchor === 'place' && slot.placeId !== null) return placeSpot(slot.placeId, seatIndex) ?? home.door;
  return home.door;
}

const yawTowards = (from: Point, to: Point) => (Math.atan2(to.x - from.x, to.z - from.z) * 180) / Math.PI;

/**
 * Pose of an AI founder at a fractional game hour (`hourFloat` in [hour, hour + 1)). The founder state
 * is the truth for where they are; the routine only tells where a commuter comes from and goes to.
 */
export function npcPose(f: FounderState, seatIndex: number, day: number, hourFloat: number): NpcPose {
  const hour = Math.floor(hourFloat) % 24;
  if (f.activity === 'sleeping' || f.activity === 'burnout') {
    const bed = homeOfSlot(f.homeSlot).bed;
    return { x: bed.x, z: bed.z, yaw: 0, anim: 'sleep' };
  }
  if (f.activity === 'commuting') {
    const from = anchorOf(aiRoutineAt(day, (hour + 23) % 24, seatIndex), seatIndex, f.homeSlot);
    const to = anchorOf(aiRoutineAt(day, (hour + 1) % 24, seatIndex), seatIndex, f.homeSlot);
    const t = Math.min(1, Math.max(0, hourFloat - Math.floor(hourFloat)));
    return { x: from.x + (to.x - from.x) * t, z: from.z + (to.z - from.z) * t, yaw: yawTowards(from, to), anim: 'walk' };
  }
  if (f.activity === 'working' && f.placeId === null) {
    const desk = homeOfSlot(f.homeSlot).desk;
    return { x: desk.x, z: desk.z, yaw: 0, anim: 'sit' };
  }
  const spot = f.placeId === null ? homeOfSlot(f.homeSlot).door : (placeSpot(f.placeId, seatIndex) ?? homeOfSlot(f.homeSlot).door);
  const place = f.placeId === null ? undefined : placeById(f.placeId);
  return { x: spot.x, z: spot.z, yaw: place === undefined ? 0 : yawTowards(spot, place), anim: 'idle' };
}

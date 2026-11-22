/**
 * Daily routine of AI founders (AI_DESIGN 10): a deterministic schedule from the day, the hour and the
 * seat index. Sleep 23:00-07:00, commute, work 08:00-12:00 and 13:00-18:00 (home office or the
 * co-working), lunch at a café, gym or park twice a week, a networking evening at the plaza once a week.
 * The server writes each change as a FOUNDER_ACTIVITY command (source `system`) and computes the AI
 * avatars' positions from the same schedule (networking/world/npc-positions.ts).
 */
import type { FounderActivity } from './state.ts';

/** Where the avatar stands: in bed, at the home desk, at a place, or in the home's doorway. */
export type RoutineAnchor = 'bed' | 'desk' | 'place' | 'home';

export interface RoutineSlot {
  readonly activity: FounderActivity;
  readonly placeId: string | null;
  readonly anchor: RoutineAnchor;
}

const SLEEP: RoutineSlot = { activity: 'sleeping', placeId: null, anchor: 'bed' };
const AT_HOME: RoutineSlot = { activity: 'idle', placeId: null, anchor: 'home' };

function workSlot(seatIndex: number): RoutineSlot {
  return seatIndex % 2 === 1 ? { activity: 'working', placeId: 'coworking', anchor: 'place' } : { activity: 'working', placeId: null, anchor: 'desk' };
}

function lunchSlot(seatIndex: number): RoutineSlot {
  return { activity: 'cafe', placeId: seatIndex % 3 === 0 ? 'campus_cafe' : 'central_cafe', anchor: 'place' };
}

/** Evening plan of a day: gym, park, the plaza networking evening, or home. */
function eveningSlot(day: number, seatIndex: number): RoutineSlot | null {
  switch ((day + seatIndex) % 7) {
    case 1:
      return { activity: 'gym', placeId: 'gym', anchor: 'place' };
    case 4:
      return { activity: 'park', placeId: 'park_lawn', anchor: 'place' };
    case 3:
      return { activity: 'socialising', placeId: 'plaza', anchor: 'place' };
    default:
      return null;
  }
}

/** The routine slot of an AI founder for one game hour. */
export function aiRoutineAt(day: number, hour: number, seatIndex: number): RoutineSlot {
  if (hour >= 23 || hour < 7) return SLEEP;
  if (hour === 7) return { activity: 'commuting', placeId: null, anchor: 'home' };
  if (hour < 12) return workSlot(seatIndex);
  if (hour === 12) return lunchSlot(seatIndex);
  if (hour < 18) return workSlot(seatIndex);
  const evening = eveningSlot(day, seatIndex);
  if (evening !== null && hour < 20) return evening;
  if (hour === 18 || (evening !== null && hour === 20)) return { activity: 'commuting', placeId: null, anchor: 'home' };
  return AT_HOME;
}

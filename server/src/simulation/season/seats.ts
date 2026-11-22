/**
 * Seats (ECONOMY_RULES 31). A season always has exactly `capacity` companies. Human seats are reserved
 * at creation; during the registration window (`registrationDays`, default 14 game days) a human may
 * claim any unclaimed seat. When the window closes, every seat nobody claimed turns into an AI
 * stand-in: it takes the AI identity seeded at season creation and plays from that day on. Until then
 * stand-ins wait idle, so a stand-in never acts before a human could have taken its seat and no AI is
 * ever removed afterwards. A human arriving after the window finds no free seat (SEASON_FULL), except
 * when nobody has joined at all: then seats stay open until the first human claims one.
 */
import type { SeasonState } from './state.ts';
import { SEAT_REGISTRATION_DAYS } from './rules.ts';

export interface SeatStatus {
  readonly total: number;
  /** Human seats claimed by an account. */
  readonly humans: number;
  /** AI companies, including converted stand-ins. */
  readonly ai: number;
  /** Human seats still unclaimed: they turn into AI stand-ins when the window closes. */
  readonly open: number;
  readonly registrationEndsDay: number;
}

export function registrationDays(state: SeasonState): number {
  return state.registrationDays ?? SEAT_REGISTRATION_DAYS;
}

/**
 * Converts every unclaimed human seat into an AI stand-in once the registration window is over.
 * `isClaimed` tells whether an account owns the seat. Returns the ids converted (idempotent).
 */
export function fillOpenSeats(state: SeasonState, isClaimed: (participantId: string) => boolean): string[] {
  if (state.day < registrationDays(state)) return [];
  // Nobody has joined yet (typically a local single-player server started before the game): keep the
  // seats open so the first human is never locked out; the other seats fill as soon as one is claimed.
  const humanSeats = state.participants.filter((p) => p.kind === 'human');
  if (humanSeats.length > 0 && !humanSeats.some((p) => isClaimed(p.id))) return [];
  const converted: string[] = [];
  for (const p of state.participants) {
    if (p.kind !== 'human' || p.standIn === undefined || p.companyId !== null || isClaimed(p.id)) continue;
    p.kind = 'ai';
    p.name = p.standIn.name;
    p.aiProfileId = p.standIn.aiProfileId;
    p.aiCompanyName = p.standIn.aiCompanyName;
    p.standInActive = true;
    converted.push(p.id);
  }
  if (converted.length > 0) state.news.push({ day: state.day, text: `Registration closed: ${converted.length} open seat${converted.length === 1 ? '' : 's'} filled by AI founders.` });
  return converted;
}

export function seatStatus(state: SeasonState, isClaimed: (participantId: string) => boolean): SeatStatus {
  let humans = 0;
  let open = 0;
  let ai = 0;
  for (const p of state.participants) {
    if (p.kind === 'ai') ai++;
    else if (isClaimed(p.id)) humans++;
    else open++;
  }
  return { total: state.capacity, humans, ai, open, registrationEndsDay: registrationDays(state) };
}

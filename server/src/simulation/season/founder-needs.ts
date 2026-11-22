/**
 * Founder needs (ECONOMY_RULES 32): energy, physical and mental health, 0-100, simulated every game
 * hour from the founder's current activity (data/world/founder_needs.json). Pure and deterministic.
 *
 * The founder works like a part-time employee: every worked hour adds effective work scaled by the
 * need multiplier, and at day end that effective work becomes development points and sales capacity.
 * Burnout (any need at 0, or energy under the threshold for a whole day) forces rest days at home.
 */
import { founderNeeds } from '../world/world-data.ts';
import { notify } from './notifications.ts';
import type { FounderActivity, FounderState, SeasonState } from './state.ts';

export const NIGHT_START_HOUR = 22;
export const NIGHT_END_HOUR = 6;

export function isNightHour(hour: number): boolean {
  return hour >= NIGHT_START_HOUR || hour < NIGHT_END_HOUR;
}

const clamp = (v: number) => Math.max(0, Math.min(100, v));

function newFounder(participantId: string, homeSlot: number): FounderState {
  const start = founderNeeds().start;
  return {
    participantId,
    homeSlot,
    energy: start.energy,
    physical: start.physical,
    mental: start.mental,
    // Everyone starts at home asleep; presence (humans) and the routine (AI) set the real activity.
    activity: 'sleeping',
    placeId: null,
    workedHoursToday: 0,
    sleptHoursToday: 0,
    workMilliToday: 0,
    lastDayWorkMilli: 0,
    lowEnergyHours: 0,
    burnoutUntilDay: null,
    meetClientsDay: null,
  };
}

/** The founder records of the season, created on first use (one per seat, home slot = seat index). */
export function ensureFounders(state: SeasonState): FounderState[] {
  if (state.founders === undefined) state.founders = [];
  for (const [index, p] of state.participants.entries()) {
    if (!state.founders.some((f) => f.participantId === p.id)) state.founders.push(newFounder(p.id, index));
  }
  return state.founders;
}

export function founderOf(state: SeasonState, participantId: string): FounderState | undefined {
  return state.founders?.find((f) => f.participantId === participantId);
}

/** Home slot of a seat: its index in the season (stable for the whole season). */
export function homeSlotOf(state: SeasonState, participantId: string): number {
  return founderOf(state, participantId)?.homeSlot ?? Math.max(0, state.participants.findIndex((p) => p.id === participantId));
}

export function inBurnout(state: SeasonState, f: FounderState): boolean {
  return f.burnoutUntilDay !== null && state.day < f.burnoutUntilDay;
}

/** Weighted need 0-100 (energy, physical, mental weights from the data file). */
export function weightedNeed(f: FounderState): number {
  const w = founderNeeds().productivity.weights;
  return Math.floor((f.energy * w.energy + f.physical * w.physical + f.mental * w.mental) / 100);
}

/** Value of one worked hour in bp: 100% at or above the comfort level, falling linearly to the floor. */
export function founderMultiplierBp(f: FounderState): number {
  const p = founderNeeds().productivity;
  const need = weightedNeed(f);
  if (need >= p.fullAtWeightedNeed) return 10_000;
  return Math.max(p.minMultiplierBp, Math.floor((need * 10_000) / p.fullAtWeightedNeed));
}

function startBurnout(state: SeasonState, f: FounderState): void {
  const rules = founderNeeds().burnout;
  // Rest covers what is left of today plus `restDays` full days.
  f.burnoutUntilDay = state.day + rules.restDays + 1;
  f.activity = 'burnout';
  f.placeId = null;
  f.lowEnergyHours = 0;
  notify(state, f.participantId, {
    kind: 'burnout',
    severity: 'critical',
    title: 'Burnout',
    body: `You pushed too hard and burned out. You rest at home for the rest of today and ${rules.restDays} more days; you cannot work or meet anyone until then.`,
  });
}

/** Applies one game hour of the founder's current activity (the hour that is ending). */
export function stepFounderHour(state: SeasonState, f: FounderState): void {
  const data = founderNeeds();
  const hour = state.hour ?? 0;
  if (f.burnoutUntilDay !== null && !inBurnout(state, f)) {
    f.burnoutUntilDay = null;
    f.activity = 'sleeping';
    f.placeId = null;
  }
  if (inBurnout(state, f)) f.activity = 'burnout';
  const activity: FounderActivity = f.activity;
  if (activity === 'working') {
    const cap = data.productivity.maxEffectiveWorkHoursPerDay * 1000;
    f.workedHoursToday += 1;
    f.workMilliToday = Math.min(cap, f.workMilliToday + Math.floor(founderMultiplierBp(f) / 10));
  }
  if (activity === 'sleeping') f.sleptHoursToday += 1;
  const d = data.activities[activity];
  const night = isNightHour(hour) && activity !== 'sleeping' && activity !== 'burnout' ? data.awakeAtNight : { energy: 0, physical: 0, mental: 0 };
  f.energy = clamp(f.energy + d.energy + night.energy);
  f.physical = clamp(f.physical + d.physical + night.physical);
  f.mental = clamp(f.mental + d.mental + night.mental);
  if (activity === 'burnout') return;
  f.lowEnergyHours = f.energy < data.burnout.lowEnergyThreshold ? f.lowEnergyHours + 1 : 0;
  if (f.energy === 0 || f.physical === 0 || f.mental === 0 || f.lowEnergyHours >= data.burnout.lowEnergyHours) startBurnout(state, f);
}

/** Hourly needs of every founder. */
export function stepFoundersHour(state: SeasonState): void {
  for (const f of ensureFounders(state)) stepFounderHour(state, f);
}

/** Day rollover: the day's effective work is kept for the view and the counters restart. */
export function founderDayRollover(state: SeasonState): void {
  for (const f of state.founders ?? []) {
    f.lastDayWorkMilli = f.workMilliToday;
    f.workMilliToday = 0;
    f.workedHoursToday = 0;
    f.sleptHoursToday = 0;
  }
}

/** Effective work of the closing day as a share of the reference day (9 healthy hours), in bp. */
function workShareBp(f: FounderState): number {
  return Math.floor((f.workMilliToday * 10_000) / (founderNeeds().productivity.referenceWorkHours * 1000));
}

/**
 * Founder development output for the day being closed (milli-points). Without founder records (a
 * season stepped day by day, older saves) the founder contributes the flat legacy amount.
 */
export function founderDevMilli(state: SeasonState, ownerId: string, legacyMilli: number): number {
  const f = founderOf(state, ownerId);
  if (f === undefined) return legacyMilli;
  return Math.floor((legacyMilli * workShareBp(f)) / 10_000);
}

/**
 * Extra sales capacity the founder brings for the day being closed, in sales-manager equivalents (bp):
 * a part-time seller scaled by the day's effective work, plus one full seller on a day of client meetings.
 * `closedDay` is the day whose work is being turned into output (stepDay has already advanced `state.day`).
 */
export function founderSalesBp(state: SeasonState, ownerId: string, closedDay: number): number {
  const f = founderOf(state, ownerId);
  if (f === undefined) return 0;
  const data = founderNeeds();
  const base = Math.floor((data.founderSales.salesManagerEquivalentBp * Math.min(10_000, workShareBp(f))) / 10_000);
  const meeting = f.meetClientsDay === closedDay ? data.meetClients.salesManagerEquivalentBp : 0;
  return base + meeting;
}

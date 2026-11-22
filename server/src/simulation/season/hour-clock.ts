/**
 * Hourly clock (round 4): the season advances one game hour per tick (`tick = day * 24 + hour`).
 * Each hour applies the founders' needs for the hour that ends and resolves hourly social processes;
 * the last hour of the day runs the economic day step (`stepDay`) and the founders' day rollover.
 */
import { founderDayRollover, stepFoundersHour } from './founder-needs.ts';
import { stepDay } from './season-clock.ts';
import { resolvePoaches } from './social-effects.ts';
import type { SeasonState } from './state.ts';

export const HOURS_PER_DAY = 24;

/** Advances one game hour. Commands for the hour must be applied before calling it. */
export function stepHour(state: SeasonState): void {
  if (state.status !== 'running') return;
  stepFoundersHour(state);
  const next = (state.hour ?? 0) + 1;
  if (next < HOURS_PER_DAY) {
    state.hour = next;
    resolvePoaches(state);
    return;
  }
  state.hour = 0;
  stepDay(state);
  founderDayRollover(state);
}

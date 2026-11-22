/**
 * One game hour of the authoritative loop, shared by the live runtime and crash-recovery replay so
 * both produce the same season: AI routines (FOUNDER_ACTIVITY), social AI, then on the last hour of
 * the day the economic AI decisions, then the simulation hour (which runs the day step at 23:00).
 */
import { runAiAgents } from './agent.ts';
import { runAiRoutines } from './routine.ts';
import { runAiSocial } from './social.ts';
import { stepHour } from '../simulation/season/engine.ts';
import type { SeasonState } from '../simulation/season/state.ts';

export const LAST_HOUR = 23;

export interface HourHooks {
  /** Runs before the AI decisions of the last hour (the runtime converts unclaimed seats there). */
  readonly beforeDayStep?: () => void;
}

export function runSeasonHour(state: SeasonState, hooks: HourHooks = {}): void {
  if (state.status !== 'running') return;
  runAiRoutines(state);
  runAiSocial(state);
  if ((state.hour ?? 0) === LAST_HOUR) {
    hooks.beforeDayStep?.();
    runAiAgents(state);
  }
  stepHour(state);
}

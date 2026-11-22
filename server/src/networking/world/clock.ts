/**
 * The clock contract sent to clients (MULTIPLAYER 15): `clock { msPerDay, day, hour, minute, isNight,
 * startedAtMs }` where `startedAtMs` is the epoch ms of game day 0 hour 0, so a client can interpolate
 * `gameHours = (serverNow - startedAtMs) / msPerHour` between hourly ticks.
 */
import { isNightHour } from '../../simulation/season/founder-needs.ts';
import type { SeasonState } from '../../simulation/season/state.ts';

export interface ClockSource {
  /** Real milliseconds per game day (0 = manual clock, tests). */
  readonly msPerDay: number;
  /** Epoch ms at which game day 0 hour 0 began. */
  readonly startedAtMs: number;
}

export interface ClockPayload {
  readonly msPerDay: number;
  /** Real milliseconds per game hour (one tick); 0 with the manual clock. */
  readonly msPerTick: number;
  readonly day: number;
  readonly hour: number;
  readonly minute: number;
  readonly isNight: boolean;
  readonly startedAtMs: number;
}

export function tickOfSeason(state: SeasonState): number {
  return state.day * 24 + (state.hour ?? 0);
}

/** Fractional game hours since the season began, kept inside the current tick (the server is the truth). */
export function gameHoursNow(state: SeasonState, clock: ClockSource, nowMs: number): number {
  const tick = tickOfSeason(state);
  if (clock.msPerDay <= 0) return tick;
  const live = (nowMs - clock.startedAtMs) / (clock.msPerDay / 24);
  return Math.min(tick + 0.999, Math.max(tick, live));
}

export function clockPayload(state: SeasonState, clock: ClockSource, nowMs: number): ClockPayload {
  const hours = gameHoursNow(state, clock, nowMs);
  const hour = state.hour ?? 0;
  return {
    msPerDay: clock.msPerDay,
    msPerTick: clock.msPerDay / 24,
    day: state.day,
    hour,
    minute: Math.min(59, Math.max(0, Math.floor((hours - tickOfSeason(state)) * 60))),
    isNight: isNightHour(hour),
    startedAtMs: clock.startedAtMs,
  };
}

/**
 * Game calendar. 1 tick = 1 game hour; 1 day = 24 ticks; 1 month = 30 days = 720 ticks;
 * 1 year = 12 months = 360 days = 8,640 ticks. Tick 0 is Year 1, Month 1, Day 1, 00:00.
 * Year, month and day are 1-based; hour is 0 to 23.
 */
import type { Tick } from '../../../../shared/models/primitives.ts';

export const HOURS_PER_DAY = 24;
export const DAYS_PER_MONTH = 30;
export const MONTHS_PER_YEAR = 12;
export const TICKS_PER_DAY = HOURS_PER_DAY;
export const TICKS_PER_MONTH = TICKS_PER_DAY * DAYS_PER_MONTH;
export const TICKS_PER_YEAR = TICKS_PER_MONTH * MONTHS_PER_YEAR;

export interface GameDate {
  readonly year: number;
  readonly month: number;
  readonly day: number;
  readonly hour: number;
}

function assertTick(tick: number): void {
  if (!Number.isSafeInteger(tick) || tick < 0) {
    throw new RangeError(`Tick must be a non-negative safe integer, got ${String(tick)}`);
  }
}

export function toGameDate(tick: number): GameDate {
  assertTick(tick);
  const year = Math.floor(tick / TICKS_PER_YEAR) + 1;
  const inYear = tick % TICKS_PER_YEAR;
  const month = Math.floor(inYear / TICKS_PER_MONTH) + 1;
  const inMonth = inYear % TICKS_PER_MONTH;
  const day = Math.floor(inMonth / TICKS_PER_DAY) + 1;
  const hour = inMonth % TICKS_PER_DAY;
  return { year, month, day, hour };
}

export function fromGameDate(date: GameDate): Tick {
  const { year, month, day, hour } = date;
  const checks: [string, number, number, number][] = [
    ['year', year, 1, Number.MAX_SAFE_INTEGER],
    ['month', month, 1, MONTHS_PER_YEAR],
    ['day', day, 1, DAYS_PER_MONTH],
    ['hour', hour, 0, HOURS_PER_DAY - 1],
  ];
  for (const [name, value, lo, hi] of checks) {
    if (!Number.isInteger(value) || value < lo || value > hi) {
      throw new RangeError(`Game date ${name} must be an integer in [${lo}, ${hi}], got ${String(value)}`);
    }
  }
  const tick = (year - 1) * TICKS_PER_YEAR + (month - 1) * TICKS_PER_MONTH + (day - 1) * TICKS_PER_DAY + hour;
  assertTick(tick);
  return tick as Tick;
}

/** True at hour 0 of every day. */
export function isStartOfDay(tick: number): boolean {
  assertTick(tick);
  return tick % TICKS_PER_DAY === 0;
}

/** True at day 1, hour 0 of every month. */
export function isStartOfMonth(tick: number): boolean {
  assertTick(tick);
  return tick % TICKS_PER_MONTH === 0;
}

/** True at month 1, day 1, hour 0 of every year. */
export function isStartOfYear(tick: number): boolean {
  assertTick(tick);
  return tick % TICKS_PER_YEAR === 0;
}

/** Zero-based month number since the start of the season (tick 0 to 719 is month index 0). */
export function monthIndex(tick: number): number {
  assertTick(tick);
  return Math.floor(tick / TICKS_PER_MONTH);
}

/** Display form, e.g. `Y1 M03 D14 08:00`. */
export function formatGameDate(tick: number): string {
  const { year, month, day, hour } = toGameDate(tick);
  const two = (n: number): string => n.toString().padStart(2, '0');
  return `Y${year} M${two(month)} D${two(day)} ${two(hour)}:00`;
}

/**
 * Tick the season clock should be at: floor((now - startedAt) / msPerTick), never below 0 and
 * capped at `endTick`. A clock that reads before the start gives tick 0.
 */
export function targetTick(nowMs: number, startedAtMs: number, msPerTick: number, endTick: number): Tick {
  for (const [name, value] of [['nowMs', nowMs], ['startedAtMs', startedAtMs], ['endTick', endTick]] as const) {
    if (!Number.isSafeInteger(value)) throw new RangeError(`${name} must be a safe integer`);
  }
  if (!Number.isSafeInteger(msPerTick) || msPerTick <= 0) {
    throw new RangeError('msPerTick must be a positive safe integer');
  }
  if (endTick < 0) throw new RangeError('endTick must not be negative');
  const elapsed = nowMs - startedAtMs;
  if (elapsed <= 0) return 0 as Tick;
  let ticks = Math.floor(elapsed / msPerTick);
  // Guard against floating-point rounding of the division.
  while (ticks * msPerTick > elapsed) ticks -= 1;
  while ((ticks + 1) * msPerTick <= elapsed) ticks += 1;
  return Math.min(ticks, endTick) as Tick;
}

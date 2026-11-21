import fc from 'fast-check';
import { describe, expect, it } from 'vitest';
import {
  DAYS_PER_MONTH,
  MONTHS_PER_YEAR,
  TICKS_PER_DAY,
  TICKS_PER_MONTH,
  TICKS_PER_YEAR,
  formatGameDate,
  fromGameDate,
  isStartOfDay,
  isStartOfMonth,
  isStartOfYear,
  monthIndex,
  targetTick,
  toGameDate,
} from '../../server/src/simulation/time/calendar.ts';

describe('constants', () => {
  it('matches the brief', () => {
    expect(TICKS_PER_DAY).toBe(24);
    expect(DAYS_PER_MONTH).toBe(30);
    expect(MONTHS_PER_YEAR).toBe(12);
    expect(TICKS_PER_MONTH).toBe(720);
    expect(TICKS_PER_YEAR).toBe(8640);
  });
});

describe('toGameDate / fromGameDate', () => {
  it('starts at Year 1, Month 1, Day 1, 00:00', () => {
    expect(toGameDate(0)).toEqual({ year: 1, month: 1, day: 1, hour: 0 });
  });

  it('crosses hour, day, month and year boundaries', () => {
    expect(toGameDate(23)).toEqual({ year: 1, month: 1, day: 1, hour: 23 });
    expect(toGameDate(24)).toEqual({ year: 1, month: 1, day: 2, hour: 0 });
    expect(toGameDate(719)).toEqual({ year: 1, month: 1, day: 30, hour: 23 });
    expect(toGameDate(720)).toEqual({ year: 1, month: 2, day: 1, hour: 0 });
    expect(toGameDate(8639)).toEqual({ year: 1, month: 12, day: 30, hour: 23 });
    expect(toGameDate(8640)).toEqual({ year: 2, month: 1, day: 1, hour: 0 });
    expect(toGameDate(17_279)).toEqual({ year: 2, month: 12, day: 30, hour: 23 });
  });

  it('round-trips every tick of the first two years', () => {
    for (let tick = 0; tick < 2 * TICKS_PER_YEAR; tick++) {
      expect(fromGameDate(toGameDate(tick))).toBe(tick);
    }
  });

  it('round-trips arbitrary ticks', () => {
    fc.assert(
      fc.property(fc.integer({ min: 0, max: 10_000_000 }), (tick) => {
        expect(fromGameDate(toGameDate(tick))).toBe(tick);
      }),
    );
  });

  it('rejects out-of-range ticks and dates', () => {
    expect(() => toGameDate(-1)).toThrow(RangeError);
    expect(() => toGameDate(1.5)).toThrow(RangeError);
    expect(() => toGameDate(Number.NaN)).toThrow(RangeError);
    expect(() => fromGameDate({ year: 0, month: 1, day: 1, hour: 0 })).toThrow(RangeError);
    expect(() => fromGameDate({ year: 1, month: 13, day: 1, hour: 0 })).toThrow(RangeError);
    expect(() => fromGameDate({ year: 1, month: 1, day: 31, hour: 0 })).toThrow(RangeError);
    expect(() => fromGameDate({ year: 1, month: 1, day: 1, hour: 24 })).toThrow(RangeError);
    expect(() => fromGameDate({ year: 1, month: 1, day: 0, hour: 0 })).toThrow(RangeError);
  });
});

describe('boundaries', () => {
  it('detects the start of a day, month and year', () => {
    expect(isStartOfDay(0)).toBe(true);
    expect(isStartOfDay(1)).toBe(false);
    expect(isStartOfDay(48)).toBe(true);
    expect(isStartOfMonth(0)).toBe(true);
    expect(isStartOfMonth(24)).toBe(false);
    expect(isStartOfMonth(720)).toBe(true);
    expect(isStartOfMonth(1439)).toBe(false);
    expect(isStartOfYear(0)).toBe(true);
    expect(isStartOfYear(720)).toBe(false);
    expect(isStartOfYear(8640)).toBe(true);
  });

  it('keeps boundaries consistent with the date', () => {
    for (let tick = 0; tick < TICKS_PER_YEAR + 100; tick += 7) {
      const date = toGameDate(tick);
      expect(isStartOfDay(tick)).toBe(date.hour === 0);
      expect(isStartOfMonth(tick)).toBe(date.hour === 0 && date.day === 1);
      expect(isStartOfYear(tick)).toBe(date.hour === 0 && date.day === 1 && date.month === 1);
    }
  });

  it('numbers months from zero', () => {
    expect(monthIndex(0)).toBe(0);
    expect(monthIndex(719)).toBe(0);
    expect(monthIndex(720)).toBe(1);
    expect(monthIndex(8640)).toBe(12);
    expect(monthIndex(24 * TICKS_PER_MONTH - 1)).toBe(23);
  });
});

describe('formatGameDate', () => {
  it('formats as Y1 M03 D14 08:00', () => {
    const tick = fromGameDate({ year: 1, month: 3, day: 14, hour: 8 });
    expect(formatGameDate(tick)).toBe('Y1 M03 D14 08:00');
    expect(formatGameDate(0)).toBe('Y1 M01 D01 00:00');
    expect(formatGameDate(8640 + 23)).toBe('Y2 M01 D01 23:00');
    expect(formatGameDate(fromGameDate({ year: 12, month: 12, day: 30, hour: 5 }))).toBe('Y12 M12 D30 05:00');
  });
});

describe('targetTick', () => {
  const start = 1_700_000_000_000;
  const msPerTick = 150_000; // standard preset: 150 s per tick
  const end = 17_280;

  it('is floor((now - start) / msPerTick)', () => {
    expect(targetTick(start, start, msPerTick, end)).toBe(0);
    expect(targetTick(start + 149_999, start, msPerTick, end)).toBe(0);
    expect(targetTick(start + 150_000, start, msPerTick, end)).toBe(1);
    expect(targetTick(start + 150_000 * 24 + 1, start, msPerTick, end)).toBe(24);
  });

  it('never goes below zero before the start', () => {
    expect(targetTick(start - 10_000, start, msPerTick, end)).toBe(0);
  });

  it('is capped at the end tick', () => {
    expect(targetTick(start + 150_000 * end, start, msPerTick, end)).toBe(end);
    expect(targetTick(start + 150_000 * (end + 5000), start, msPerTick, end)).toBe(end);
  });

  it('matches exact integer division across many offsets', () => {
    fc.assert(
      fc.property(fc.integer({ min: 0, max: 10 ** 10 }), fc.integer({ min: 1, max: 10 ** 6 }), (elapsed, ms) => {
        const expected = Math.min(end, Number(BigInt(elapsed) / BigInt(ms)));
        expect(targetTick(start + elapsed, start, ms, end)).toBe(expected);
      }),
    );
  });

  it('rejects invalid parameters', () => {
    expect(() => targetTick(start, start, 0, end)).toThrow(RangeError);
    expect(() => targetTick(start, start, -5, end)).toThrow(RangeError);
    expect(() => targetTick(start, start, 1.5, end)).toThrow(RangeError);
    expect(() => targetTick(Number.NaN, start, msPerTick, end)).toThrow(RangeError);
    expect(() => targetTick(start, start, msPerTick, -1)).toThrow(RangeError);
  });
});

import fc from 'fast-check';
import { describe, expect, it } from 'vitest';
import {
  MoneyError,
  abs,
  add,
  allocate,
  cents,
  divRoundHalfEven,
  eq,
  formatCents,
  fromEuros,
  gt,
  gte,
  isZero,
  lt,
  lte,
  max,
  min,
  mulBp,
  mulDiv,
  neg,
  sub,
  sum,
} from '../../server/src/simulation/finance/money.ts';

function codeOf(fn: () => unknown): string | undefined {
  try {
    fn();
  } catch (error) {
    return error instanceof MoneyError ? error.code : `other:${String(error)}`;
  }
  return undefined;
}

describe('cents', () => {
  it('accepts safe integers and normalizes negative zero', () => {
    expect(cents(0)).toBe(0);
    expect(cents(-5)).toBe(-5);
    expect(Object.is(cents(-0), 0)).toBe(true);
    expect(cents(Number.MAX_SAFE_INTEGER)).toBe(Number.MAX_SAFE_INTEGER);
  });

  it('rejects floats, NaN and infinities', () => {
    expect(codeOf(() => cents(1.5))).toBe('NOT_INTEGER');
    expect(codeOf(() => cents(0.1 + 0.2))).toBe('NOT_INTEGER');
    expect(codeOf(() => cents(Number.NaN))).toBe('NOT_INTEGER');
    expect(codeOf(() => cents(Number.POSITIVE_INFINITY))).toBe('NOT_INTEGER');
  });

  it('rejects unsafe integers', () => {
    expect(codeOf(() => cents(2 ** 53))).toBe('UNSAFE_INTEGER');
    expect(codeOf(() => cents(-(2 ** 53)))).toBe('UNSAFE_INTEGER');
  });

  it('rejects non-numbers', () => {
    expect(codeOf(() => cents('5' as unknown as number))).toBe('NOT_INTEGER');
  });
});

describe('fromEuros and formatCents', () => {
  it('parses exact decimal strings', () => {
    expect(fromEuros('10000.00')).toBe(1_000_000);
    expect(fromEuros('250')).toBe(25_000);
    expect(fromEuros('0.07')).toBe(7);
    expect(fromEuros('12.5')).toBe(1250);
    expect(fromEuros('-1234.56')).toBe(-123_456);
    expect(fromEuros('0.1')).toBe(10);
  });

  it('rejects malformed input and sub-cent precision', () => {
    for (const bad of ['', '1.234', '1,5', '€5', ' 5', '5 ', '1e3', '.5', '5.', '--5', 'abc']) {
      expect(codeOf(() => fromEuros(bad))).toBe('INVALID_FORMAT');
    }
  });

  it('formats with English separators', () => {
    expect(formatCents(1_000_000)).toBe('€10,000.00');
    expect(formatCents(-123_456)).toBe('-€1,234.56');
    expect(formatCents(0)).toBe('€0.00');
    expect(formatCents(5)).toBe('€0.05');
    expect(formatCents(123_456_789_00)).toBe('€123,456,789.00');
  });

  it('round-trips through formatting', () => {
    fc.assert(
      fc.property(fc.integer({ min: -1_000_000_000_000, max: 1_000_000_000_000 }), (n) => {
        const text = formatCents(n).replace('€', '').replace(/,/g, '');
        expect(fromEuros(text)).toBe(n);
      }),
    );
  });
});

describe('arithmetic and comparison', () => {
  it('adds, subtracts, negates and sums exactly', () => {
    expect(add(10, 5)).toBe(15);
    expect(sub(10, 15)).toBe(-5);
    expect(neg(7)).toBe(-7);
    expect(Object.is(neg(0), 0)).toBe(true);
    expect(sum([1, 2, 3, -6])).toBe(0);
    expect(sum([])).toBe(0);
    expect(abs(-9)).toBe(9);
  });

  it('refuses results beyond the safe range', () => {
    expect(codeOf(() => add(Number.MAX_SAFE_INTEGER, 1))).toBe('UNSAFE_INTEGER');
    expect(codeOf(() => sub(Number.MIN_SAFE_INTEGER, 1))).toBe('UNSAFE_INTEGER');
    expect(codeOf(() => sum([Number.MAX_SAFE_INTEGER, 1]))).toBe('UNSAFE_INTEGER');
  });

  it('sums without intermediate overflow when the total is safe', () => {
    expect(sum([Number.MAX_SAFE_INTEGER, 5, -5])).toBe(Number.MAX_SAFE_INTEGER);
    expect(sum([Number.MAX_SAFE_INTEGER, Number.MAX_SAFE_INTEGER, -Number.MAX_SAFE_INTEGER])).toBe(
      Number.MAX_SAFE_INTEGER,
    );
  });

  it('rejects floats in every operation', () => {
    expect(codeOf(() => add(1.5, 1))).toBe('NOT_INTEGER');
    expect(codeOf(() => sub(1, 0.5))).toBe('NOT_INTEGER');
    expect(codeOf(() => sum([1, 2.5]))).toBe('NOT_INTEGER');
    expect(codeOf(() => mulBp(100, 12.5))).toBe('NOT_INTEGER');
    expect(codeOf(() => allocate(100.5, [1, 1]))).toBe('NOT_INTEGER');
  });

  it('compares', () => {
    expect(eq(3, 3)).toBe(true);
    expect(lt(2, 3)).toBe(true);
    expect(lte(3, 3)).toBe(true);
    expect(gt(4, 3)).toBe(true);
    expect(gte(3, 3)).toBe(true);
    expect(min(2, 3)).toBe(2);
    expect(max(2, 3)).toBe(3);
    expect(isZero(0)).toBe(true);
    expect(isZero(1)).toBe(false);
  });
});

describe('divRoundHalfEven', () => {
  it('rounds exact halves to the even neighbour', () => {
    expect(divRoundHalfEven(1, 2)).toBe(0);
    expect(divRoundHalfEven(3, 2)).toBe(2);
    expect(divRoundHalfEven(5, 2)).toBe(2);
    expect(divRoundHalfEven(7, 2)).toBe(4);
    expect(divRoundHalfEven(-1, 2)).toBe(0);
    expect(divRoundHalfEven(-3, 2)).toBe(-2);
    expect(divRoundHalfEven(-5, 2)).toBe(-2);
    expect(divRoundHalfEven(25, 10)).toBe(2);
    expect(divRoundHalfEven(35, 10)).toBe(4);
  });

  it('rounds non-halves to the nearest integer', () => {
    expect(divRoundHalfEven(1, 3)).toBe(0);
    expect(divRoundHalfEven(2, 3)).toBe(1);
    expect(divRoundHalfEven(-2, 3)).toBe(-1);
    expect(divRoundHalfEven(7, 4)).toBe(2);
    expect(divRoundHalfEven(9, 4)).toBe(2);
    expect(divRoundHalfEven(11, 4)).toBe(3);
  });

  it('handles negative denominators and exact division', () => {
    expect(divRoundHalfEven(5, -2)).toBe(-2);
    expect(divRoundHalfEven(-5, -2)).toBe(2);
    expect(divRoundHalfEven(10, 5)).toBe(2);
    expect(Object.is(divRoundHalfEven(0, 7), 0)).toBe(true);
  });

  it('rejects division by zero and floats', () => {
    expect(codeOf(() => divRoundHalfEven(1, 0))).toBe('DIVISION_BY_ZERO');
    expect(codeOf(() => divRoundHalfEven(1.5, 2))).toBe('NOT_INTEGER');
  });

  it('stays within half a unit of the true quotient', () => {
    fc.assert(
      fc.property(
        fc.integer({ min: -1_000_000_000, max: 1_000_000_000 }),
        fc.integer({ min: 1, max: 1_000_000 }),
        (n, d) => {
          const q = divRoundHalfEven(n, d);
          // |q - n/d| <= 1/2  <=>  |q*d - n| * 2 <= d
          expect(Math.abs(q * d - n) * 2).toBeLessThanOrEqual(d);
        },
      ),
    );
  });
});

describe('mulDiv and mulBp', () => {
  it('computes exact large products with BigInt intermediates', () => {
    // 4e15 * 4e15 overflows 2^53 by far; the quotient is exact.
    expect(mulDiv(4_000_000_000_000_000, 4_000_000_000_000_000, 4_000_000_000_000_000)).toBe(4_000_000_000_000_000);
    expect(mulDiv(9_007_199_254_740_991, 9_007_199_254_740_991, 9_007_199_254_740_991)).toBe(9_007_199_254_740_991);
    expect(mulDiv(1_000_000_000_000, 1_000_000_000_000, 1_000_000_000_000_000)).toBe(1_000_000_000);
  });

  it('rounds half to even', () => {
    expect(mulDiv(5, 1, 2)).toBe(2);
    expect(mulDiv(7, 1, 2)).toBe(4);
    expect(mulDiv(15, 1, 10)).toBe(2);
    expect(mulDiv(-15, 1, 10)).toBe(-2);
    expect(mulDiv(25, 1, 10)).toBe(2);
  });

  it('throws when the result is not a safe integer', () => {
    expect(codeOf(() => mulDiv(Number.MAX_SAFE_INTEGER, 2, 1))).toBe('UNSAFE_INTEGER');
    expect(codeOf(() => mulDiv(1, 1, 0))).toBe('DIVISION_BY_ZERO');
  });

  it('applies basis points', () => {
    expect(mulBp(100_000, 290)).toBe(2_900); // 2.9% of 1,000.00
    expect(mulBp(1_000, 1)).toBe(0); // 0.1 rounds to 0
    expect(mulBp(5_000, 1)).toBe(0); // 0.5 rounds to even 0
    expect(mulBp(15_000, 1)).toBe(2); // 1.5 rounds to even 2
    expect(mulBp(25_000, 1)).toBe(2); // 2.5 rounds to even 2
    expect(mulBp(-15_000, 1)).toBe(-2);
    expect(mulBp(123_456_789_012, 10_000)).toBe(123_456_789_012);
    expect(mulBp(123_456_789_012, 0)).toBe(0);
  });
});

describe('allocate', () => {
  it('splits by largest remainder, ties to the lowest index', () => {
    expect(allocate(100, [1, 1, 1])).toEqual([34, 33, 33]);
    expect(allocate(10, [1, 1])).toEqual([5, 5]);
    expect(allocate(1, [1, 1, 1])).toEqual([1, 0, 0]);
    expect(allocate(100, [50, 30, 20])).toEqual([50, 30, 20]);
    expect(allocate(7, [2, 1])).toEqual([5, 2]);
    expect(allocate(0, [3, 4])).toEqual([0, 0]);
  });

  it('gives the extra cent to the biggest remainder first', () => {
    // 10 * [1,2,2] / 5 = 2, 4, 4 exactly; 11 -> 2.2, 4.4, 4.4 -> floors 2,4,4 (sum 10), remainders .2,.4,.4
    expect(allocate(11, [1, 2, 2])).toEqual([2, 5, 4]);
  });

  it('skips zero weights', () => {
    expect(allocate(5, [0, 1, 0])).toEqual([0, 5, 0]);
    expect(allocate(5, [0, 1, 1])).toEqual([0, 3, 2]);
  });

  it('allocates negative totals by magnitude', () => {
    expect(allocate(-100, [1, 1, 1])).toEqual([-34, -33, -33]);
  });

  it('rejects invalid weights', () => {
    expect(codeOf(() => allocate(10, []))).toBe('INVALID_WEIGHTS');
    expect(codeOf(() => allocate(10, [0, 0]))).toBe('INVALID_WEIGHTS');
    expect(codeOf(() => allocate(10, [1, -1]))).toBe('INVALID_WEIGHTS');
    expect(codeOf(() => allocate(10, [1, 0.5]))).toBe('NOT_INTEGER');
  });

  it('always sums exactly to the total and stays within one cent of the ideal share', () => {
    fc.assert(
      fc.property(
        fc.integer({ min: -1_000_000_000_000, max: 1_000_000_000_000 }),
        fc.array(fc.integer({ min: 0, max: 1_000_000 }), { minLength: 1, maxLength: 12 }).filter((w) => w.some((x) => x > 0)),
        (total, weights) => {
          const parts = allocate(total, weights);
          expect(parts).toHaveLength(weights.length);
          expect(sum(parts)).toBe(total);
          const weightSum = weights.reduce((a, b) => a + b, 0);
          parts.forEach((part, i) => {
            const ideal = (total * (weights[i] as number)) / weightSum;
            expect(Math.abs(part - ideal)).toBeLessThan(1 + 1e-3);
            if (weights[i] === 0) expect(part).toBe(0);
          });
        },
      ),
    );
  });

  it('handles totals near the safe limit exactly', () => {
    const parts = allocate(Number.MAX_SAFE_INTEGER, [1, 1, 1]);
    expect(sum(parts)).toBe(Number.MAX_SAFE_INTEGER);
  });
});

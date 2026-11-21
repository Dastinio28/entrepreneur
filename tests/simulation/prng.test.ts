import fc from 'fast-check';
import { describe, expect, it } from 'vitest';
import { createRng, deriveStream, fromState, hashSeed } from '../../server/src/simulation/random/prng.ts';

function take(next: () => number, n: number): number[] {
  return Array.from({ length: n }, next);
}

describe('createRng', () => {
  it('produces the same sequence for the same seed', () => {
    const a = createRng('season-42');
    const b = createRng('season-42');
    expect(take(() => a.nextU32(), 1000)).toEqual(take(() => b.nextU32(), 1000));
  });

  it('produces different sequences for different seeds, including near-identical ones', () => {
    const a = take(() => createRng('seed-a').nextU32(), 1);
    const b = take(() => createRng('seed-b').nextU32(), 1);
    expect(a).not.toEqual(b);
    const x = createRng('season-1');
    const y = createRng('season-2');
    expect(take(() => x.nextU32(), 20)).not.toEqual(take(() => y.nextU32(), 20));
  });

  it('emits unsigned 32-bit integers and hashes seeds deterministically', () => {
    const rng = createRng('entrepreneur');
    for (const value of take(() => rng.nextU32(), 1000)) {
      expect(Number.isInteger(value)).toBe(true);
      expect(value).toBeGreaterThanOrEqual(0);
      expect(value).toBeLessThan(2 ** 32);
    }
    expect(hashSeed('entrepreneur')).toEqual(hashSeed('entrepreneur'));
    expect(hashSeed('entrepreneur')).not.toEqual(hashSeed('entrepreneur '));
  });
});

describe('deriveStream', () => {
  it('derives deterministic but independent streams', () => {
    const m1 = deriveStream('seed', 'market');
    const m2 = deriveStream('seed', 'market');
    const ev = deriveStream('seed', 'events');
    const other = deriveStream('other-seed', 'market');
    const seqM1 = take(() => m1.nextU32(), 50);
    expect(take(() => m2.nextU32(), 50)).toEqual(seqM1);
    expect(take(() => ev.nextU32(), 50)).not.toEqual(seqM1);
    expect(take(() => other.nextU32(), 50)).not.toEqual(seqM1);
  });

  it('does not confuse seed and stream name boundaries', () => {
    const a = deriveStream('ab', 'c');
    const b = deriveStream('a', 'bc');
    expect(take(() => a.nextU32(), 10)).not.toEqual(take(() => b.nextU32(), 10));
  });
});

describe('nextInt', () => {
  it('stays within inclusive bounds and hits both ends', () => {
    const rng = createRng('bounds');
    const seen = new Set<number>();
    for (let i = 0; i < 2000; i++) {
      const v = rng.nextInt(-3, 4);
      expect(v).toBeGreaterThanOrEqual(-3);
      expect(v).toBeLessThanOrEqual(4);
      seen.add(v);
    }
    expect([...seen].sort((a, b) => a - b)).toEqual([-3, -2, -1, 0, 1, 2, 3, 4]);
  });

  it('returns the only value of a single-value range', () => {
    const rng = createRng('single');
    expect(rng.nextInt(7, 7)).toBe(7);
    expect(rng.nextInt(0, 0)).toBe(0);
  });

  it('spreads evenly over a non-power-of-two range (no modulo bias)', () => {
    const rng = createRng('uniform-2');
    const counts = new Array<number>(6).fill(0);
    const n = 120_000;
    for (let i = 0; i < n; i++) {
      const v = rng.nextInt(1, 6);
      counts[v - 1] = (counts[v - 1] ?? 0) + 1;
    }
    const expected = n / 6;
    for (const c of counts) expect(Math.abs(c - expected) / expected).toBeLessThan(0.03);
  });

  it('supports ranges wider than 32 bits', () => {
    const rng = createRng('wide');
    for (let i = 0; i < 500; i++) {
      const v = rng.nextInt(0, 2 ** 40);
      expect(Number.isSafeInteger(v)).toBe(true);
      expect(v).toBeGreaterThanOrEqual(0);
      expect(v).toBeLessThanOrEqual(2 ** 40);
    }
    const huge = rng.nextInt(-(2 ** 52), 2 ** 52 - 1);
    expect(Number.isSafeInteger(huge)).toBe(true);
  });

  it('rejects invalid bounds', () => {
    const rng = createRng('invalid');
    expect(() => rng.nextInt(5, 4)).toThrow(RangeError);
    expect(() => rng.nextInt(0.5, 3)).toThrow(RangeError);
    expect(() => rng.nextInt(0, Number.MAX_SAFE_INTEGER)).not.toThrow();
    expect(() => rng.nextInt(Number.MIN_SAFE_INTEGER, Number.MAX_SAFE_INTEGER)).toThrow(RangeError);
  });

  it('holds its bounds for arbitrary seeds and ranges', () => {
    fc.assert(
      fc.property(fc.string(), fc.integer({ min: -1_000_000, max: 1_000_000 }), fc.nat(1_000_000), (seed, min, span) => {
        const rng = createRng(seed);
        const max = min + span;
        for (let i = 0; i < 20; i++) {
          const v = rng.nextInt(min, max);
          expect(v).toBeGreaterThanOrEqual(min);
          expect(v).toBeLessThanOrEqual(max);
        }
      }),
    );
  });
});

describe('nextBp, chance, pick, shuffle', () => {
  it('nextBp is in [0, 9999]', () => {
    const rng = createRng('bp');
    for (let i = 0; i < 1000; i++) {
      const v = rng.nextBp();
      expect(v).toBeGreaterThanOrEqual(0);
      expect(v).toBeLessThanOrEqual(9999);
    }
  });

  it('chance honours its extremes and is roughly calibrated', () => {
    const rng = createRng('chance');
    for (let i = 0; i < 200; i++) {
      expect(rng.chance(0)).toBe(false);
      expect(rng.chance(1_000_000)).toBe(true);
    }
    let hits = 0;
    const n = 100_000;
    for (let i = 0; i < n; i++) if (rng.chance(250_000)) hits += 1;
    expect(Math.abs(hits / n - 0.25)).toBeLessThan(0.01);
    expect(() => rng.chance(-1)).toThrow(RangeError);
    expect(() => rng.chance(1_000_001)).toThrow(RangeError);
    expect(() => rng.chance(0.5)).toThrow(RangeError);
  });

  it('pick returns members and rejects an empty list', () => {
    const rng = createRng('pick');
    const items = ['a', 'b', 'c'];
    const seen = new Set<string>();
    for (let i = 0; i < 200; i++) seen.add(rng.pick(items));
    expect(seen).toEqual(new Set(items));
    expect(() => rng.pick([])).toThrow(RangeError);
  });

  it('shuffle returns a permutation without touching the input', () => {
    const rng = createRng('shuffle');
    const input = Array.from({ length: 30 }, (_, i) => i);
    const copy = input.slice();
    const out = rng.shuffle(input);
    expect(input).toEqual(copy);
    expect([...out].sort((a, b) => a - b)).toEqual(input);
    expect(out).not.toEqual(input);
    expect(rng.shuffle([])).toEqual([]);
    expect(rng.shuffle([1])).toEqual([1]);
  });

  it('shuffle is deterministic and reaches every position', () => {
    expect(createRng('s').shuffle([1, 2, 3, 4, 5, 6])).toEqual(createRng('s').shuffle([1, 2, 3, 4, 5, 6]));
    const rng = createRng('positions');
    const firstSeen = new Set<number>();
    for (let i = 0; i < 300; i++) firstSeen.add(rng.shuffle([0, 1, 2, 3])[0] as number);
    expect(firstSeen).toEqual(new Set([0, 1, 2, 3]));
  });
});

describe('state round-trip', () => {
  it('restores a generator that continues identically', () => {
    const original = createRng('state');
    take(() => original.nextU32(), 37);
    const restored = fromState(JSON.parse(JSON.stringify(original.getState())));
    expect(take(() => restored.nextU32(), 200)).toEqual(take(() => original.nextU32(), 200));
    expect(restored.getState()).toEqual(original.getState());
  });

  it('keeps helper methods in sync after restoring', () => {
    const a = createRng('helpers');
    const b = fromState(a.getState());
    expect(a.nextInt(0, 99)).toBe(b.nextInt(0, 99));
    expect(a.shuffle([1, 2, 3, 4, 5])).toEqual(b.shuffle([1, 2, 3, 4, 5]));
  });

  it('rejects invalid state', () => {
    expect(() => fromState({ a: -1, b: 0, c: 0, d: 0 })).toThrow(RangeError);
    expect(() => fromState({ a: 0, b: 1.5, c: 0, d: 0 })).toThrow(RangeError);
    expect(() => fromState({ a: 0, b: 0, c: 2 ** 32, d: 0 })).toThrow(RangeError);
  });
});

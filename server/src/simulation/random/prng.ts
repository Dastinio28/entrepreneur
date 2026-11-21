/**
 * Deterministic pseudo-random number generation for the simulation.
 *
 * Seed strings are hashed with cyrb128 into four 32-bit words that feed sfc32. The generator is
 * pure integer arithmetic, so the same seed yields the same sequence on every platform.
 * Independent streams (market, events, one per AI, ...) are derived from the season seed by name.
 * Nothing here reads the clock or `Math.random`.
 */

/** Serializable generator state: the four sfc32 words, each an unsigned 32-bit integer. */
export interface RngState {
  readonly a: number;
  readonly b: number;
  readonly c: number;
  readonly d: number;
}

export interface Rng {
  /** Next unsigned 32-bit integer, 0 to 4,294,967,295. */
  nextU32(): number;
  /** Unbiased integer in [minInclusive, maxInclusive] by rejection sampling. Range up to 2^53. */
  nextInt(minInclusive: number, maxInclusive: number): number;
  /** Unbiased integer in [0, 9999]. */
  nextBp(): number;
  /** True with probability ppm / 1,000,000. `ppm` is an integer in [0, 1,000,000]. */
  chance(ppm: number): boolean;
  /** Uniformly chosen element of a non-empty list. */
  pick<T>(items: readonly T[]): T;
  /** New array with the items in uniformly random order (Fisher-Yates). The input is untouched. */
  shuffle<T>(items: readonly T[]): T[];
  getState(): RngState;
}

const TWO_POW_32 = 4_294_967_296;
const TWO_POW_53 = 9_007_199_254_740_992;

/** cyrb128: hashes a string to four unsigned 32-bit words. */
export function hashSeed(seed: string): [number, number, number, number] {
  let h1 = 1779033703;
  let h2 = 3144134277;
  let h3 = 1013904242;
  let h4 = 2773480762;
  for (let i = 0; i < seed.length; i++) {
    const k = seed.charCodeAt(i);
    h1 = h2 ^ Math.imul(h1 ^ k, 597399067);
    h2 = h3 ^ Math.imul(h2 ^ k, 2869860233);
    h3 = h4 ^ Math.imul(h3 ^ k, 951274213);
    h4 = h1 ^ Math.imul(h4 ^ k, 2716044179);
  }
  h1 = Math.imul(h3 ^ (h1 >>> 18), 597399067);
  h2 = Math.imul(h4 ^ (h2 >>> 22), 2869860233);
  h3 = Math.imul(h1 ^ (h3 >>> 17), 951274213);
  h4 = Math.imul(h2 ^ (h4 >>> 19), 2716044179);
  h1 ^= h2 ^ h3 ^ h4;
  h2 ^= h1;
  h3 ^= h1;
  h4 ^= h1;
  return [h1 >>> 0, h2 >>> 0, h3 >>> 0, h4 >>> 0];
}

function isU32(value: number): boolean {
  return Number.isInteger(value) && value >= 0 && value < TWO_POW_32;
}

function fromWords(a0: number, b0: number, c0: number, d0: number): Rng {
  let a = a0 | 0;
  let b = b0 | 0;
  let c = c0 | 0;
  let d = d0 | 0;

  const nextU32 = (): number => {
    // sfc32
    const t = (((a + b) | 0) + d) | 0;
    d = (d + 1) | 0;
    a = b ^ (b >>> 9);
    b = (c + (c << 3)) | 0;
    c = (c << 21) | (c >>> 11);
    c = (c + t) | 0;
    return t >>> 0;
  };

  /** Uniform integer in [0, range) for range in [1, 2^53], by rejection sampling. */
  const below = (range: number): number => {
    if (range <= TWO_POW_32) {
      const limit = TWO_POW_32 - (TWO_POW_32 % range);
      let x = nextU32();
      while (x >= limit) x = nextU32();
      return x % range;
    }
    const limit = TWO_POW_53 - (TWO_POW_53 % range);
    let x = (nextU32() >>> 11) * TWO_POW_32 + nextU32();
    while (x >= limit) x = (nextU32() >>> 11) * TWO_POW_32 + nextU32();
    return x % range;
  };

  const nextInt = (minInclusive: number, maxInclusive: number): number => {
    if (!Number.isSafeInteger(minInclusive) || !Number.isSafeInteger(maxInclusive)) {
      throw new RangeError('nextInt bounds must be safe integers');
    }
    if (maxInclusive < minInclusive) throw new RangeError('nextInt: max must be >= min');
    const range = maxInclusive - minInclusive + 1;
    if (range > TWO_POW_53) {
      throw new RangeError('nextInt: range is larger than 2^53');
    }
    return minInclusive + below(range);
  };

  const pick = <T>(items: readonly T[]): T => {
    if (items.length === 0) throw new RangeError('pick: empty list');
    return items[below(items.length)] as T;
  };

  const shuffle = <T>(items: readonly T[]): T[] => {
    const result = items.slice();
    for (let i = result.length - 1; i > 0; i--) {
      const j = below(i + 1);
      const tmp = result[i] as T;
      result[i] = result[j] as T;
      result[j] = tmp;
    }
    return result;
  };

  return {
    nextU32,
    nextInt,
    nextBp: () => below(10_000),
    chance: (ppm: number): boolean => {
      if (!Number.isInteger(ppm) || ppm < 0 || ppm > 1_000_000) {
        throw new RangeError('chance: ppm must be an integer in [0, 1,000,000]');
      }
      return below(1_000_000) < ppm;
    },
    pick,
    shuffle,
    getState: () => ({ a: a >>> 0, b: b >>> 0, c: c >>> 0, d: d >>> 0 }),
  };
}

/** Creates a generator from a seed string. */
export function createRng(seed: string): Rng {
  const [a, b, c, d] = hashSeed(seed);
  const rng = fromWords(a, b, c, d);
  for (let i = 0; i < 15; i++) rng.nextU32(); // warm-up: decorrelate close seeds
  return rng;
}

/** Restores a generator from `getState()`; it continues exactly where the original left off. */
export function fromState(state: RngState): Rng {
  for (const word of [state.a, state.b, state.c, state.d]) {
    if (!isU32(word)) throw new RangeError('Invalid RNG state: words must be unsigned 32-bit integers');
  }
  return fromWords(state.a, state.b, state.c, state.d);
}

/** Derives an independent named stream (e.g. `market`, `events`, `ai:participant_3`) from the season seed. */
export function deriveStream(seasonSeed: string, streamName: string): Rng {
  return createRng(`${seasonSeed.length}:${seasonSeed}|${streamName}`);
}

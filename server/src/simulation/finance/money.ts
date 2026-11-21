/**
 * Integer-cents money helpers. No floating point anywhere: every operation either stays within
 * safe integers or goes through BigInt, and every result is re-validated as a safe integer.
 * Rational to integer conversions round half to even (banker's rounding).
 */
import type { Bp, Cents } from '../../../../shared/models/primitives.ts';

export const MONEY_ERROR_CODES = [
  'NOT_INTEGER',
  'UNSAFE_INTEGER',
  'INVALID_FORMAT',
  'DIVISION_BY_ZERO',
  'INVALID_WEIGHTS',
] as const;
export type MoneyErrorCode = (typeof MONEY_ERROR_CODES)[number];

export class MoneyError extends Error {
  readonly code: MoneyErrorCode;

  constructor(code: MoneyErrorCode, message: string) {
    super(message);
    this.name = 'MoneyError';
    this.code = code;
  }
}

/** Validates a plain number as a safe integer. Normalizes negative zero to zero. */
function safeInt(value: number, label: string): number {
  if (typeof value !== 'number' || !Number.isInteger(value)) {
    throw new MoneyError('NOT_INTEGER', `${label} must be an integer, got ${String(value)}`);
  }
  if (!Number.isSafeInteger(value)) {
    throw new MoneyError('UNSAFE_INTEGER', `${label} is outside the safe integer range: ${String(value)}`);
  }
  return value === 0 ? 0 : value;
}

/** Converts a BigInt back to a safe integer number. */
function fromBig(value: bigint, label: string): number {
  if (value > BigInt(Number.MAX_SAFE_INTEGER) || value < BigInt(Number.MIN_SAFE_INTEGER)) {
    throw new MoneyError('UNSAFE_INTEGER', `${label} exceeds the safe integer range`);
  }
  return Number(value);
}

/** Asserts that n is a safe integer and brands it as cents. */
export function cents(n: number): Cents {
  return safeInt(n, 'cents') as Cents;
}

/** Parses an exact decimal euro string such as "10000.00", "-12.5" or "7" into cents. */
export function fromEuros(text: string): Cents {
  const match = /^(-)?(\d{1,15})(?:\.(\d{1,2}))?$/.exec(text);
  if (match === null) {
    throw new MoneyError('INVALID_FORMAT', `Invalid euro amount: "${text}"`);
  }
  const [, sign, whole = '0', fraction = ''] = match;
  const value = Number(whole) * 100 + Number(fraction.padEnd(2, '0'));
  return cents(sign === '-' ? -value : value);
}

/** Formats cents as English-style euros: `€10,000.00`, negative `-€1,234.56`. */
export function formatCents(amount: number): string {
  const value = safeInt(amount, 'amount');
  const abs = BigInt(value < 0 ? -value : value);
  const whole = (abs / 100n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  const fraction = (abs % 100n).toString().padStart(2, '0');
  return `${value < 0 ? '-' : ''}€${whole}.${fraction}`;
}

export const ZERO: Cents = 0 as Cents;

export function add(a: number, b: number): Cents {
  return cents(safeInt(a, 'a') + safeInt(b, 'b'));
}

export function sub(a: number, b: number): Cents {
  return cents(safeInt(a, 'a') - safeInt(b, 'b'));
}

export function neg(a: number): Cents {
  return cents(-safeInt(a, 'a'));
}

/** Exact sum of a list of cents. Intermediates use BigInt, so only the final total must be safe. */
export function sum(values: readonly number[]): Cents {
  let total = 0n;
  for (const value of values) total += BigInt(safeInt(value, 'value'));
  return fromBig(total, 'sum') as Cents;
}

export function eq(a: number, b: number): boolean {
  return safeInt(a, 'a') === safeInt(b, 'b');
}

export function lt(a: number, b: number): boolean {
  return safeInt(a, 'a') < safeInt(b, 'b');
}

export function lte(a: number, b: number): boolean {
  return safeInt(a, 'a') <= safeInt(b, 'b');
}

export function gt(a: number, b: number): boolean {
  return safeInt(a, 'a') > safeInt(b, 'b');
}

export function gte(a: number, b: number): boolean {
  return safeInt(a, 'a') >= safeInt(b, 'b');
}

export function min(a: number, b: number): Cents {
  return cents(Math.min(safeInt(a, 'a'), safeInt(b, 'b')));
}

export function max(a: number, b: number): Cents {
  return cents(Math.max(safeInt(a, 'a'), safeInt(b, 'b')));
}

export function abs(a: number): Cents {
  const value = safeInt(a, 'a');
  return cents(value < 0 ? -value : value);
}

export function isZero(a: number): boolean {
  return safeInt(a, 'a') === 0;
}

/** BigInt core: numerator / denominator rounded half to even. */
export function divRoundHalfEvenBig(numerator: bigint, denominator: bigint): bigint {
  if (denominator === 0n) throw new MoneyError('DIVISION_BY_ZERO', 'Division by zero');
  let n = numerator;
  let d = denominator;
  if (d < 0n) {
    n = -n;
    d = -d;
  }
  const negative = n < 0n;
  const absN = negative ? -n : n;
  let quotient = absN / d;
  const remainder = absN % d;
  const twice = remainder * 2n;
  if (twice > d || (twice === d && quotient % 2n === 1n)) quotient += 1n;
  return negative ? -quotient : quotient;
}

/** numerator / denominator rounded half to even, for safe integers. */
export function divRoundHalfEven(numerator: number, denominator: number): number {
  const result = divRoundHalfEvenBig(
    BigInt(safeInt(numerator, 'numerator')),
    BigInt(safeInt(denominator, 'denominator')),
  );
  return fromBig(result, 'quotient');
}

/** a * b / c rounded half to even, with a BigInt intermediate product. */
export function mulDiv(a: number, b: number, c: number): number {
  const product = BigInt(safeInt(a, 'a')) * BigInt(safeInt(b, 'b'));
  return fromBig(divRoundHalfEvenBig(product, BigInt(safeInt(c, 'c'))), 'mulDiv result');
}

/** amount * bp / 10,000 rounded half to even. */
export function mulBp(amount: number, bp: Bp | number): Cents {
  return cents(mulDiv(amount, bp, 10_000));
}

/**
 * Splits a total across weights by the largest remainder method: parts sum exactly to the total,
 * ties go to the lowest index. Weights are non-negative safe integers with a positive sum.
 * A negative total is allocated by magnitude and negated.
 */
export function allocate(total: number, weights: readonly number[]): Cents[] {
  const amount = safeInt(total, 'total');
  if (weights.length === 0) {
    throw new MoneyError('INVALID_WEIGHTS', 'At least one weight is required');
  }
  let weightSum = 0n;
  for (const weight of weights) {
    if (safeInt(weight, 'weight') < 0) {
      throw new MoneyError('INVALID_WEIGHTS', 'Weights must be non-negative');
    }
    weightSum += BigInt(weight);
  }
  if (weightSum === 0n) throw new MoneyError('INVALID_WEIGHTS', 'Weights must not all be zero');

  const magnitude = BigInt(amount < 0 ? -amount : amount);
  const shares: bigint[] = [];
  const remainders: bigint[] = [];
  let allocated = 0n;
  for (const weight of weights) {
    const scaled = magnitude * BigInt(weight);
    const share = scaled / weightSum;
    shares.push(share);
    remainders.push(scaled % weightSum);
    allocated += share;
  }
  let leftover = Number(magnitude - allocated);
  const order = weights
    .map((_, index) => index)
    .sort((i, j) => {
      const ri = remainders[i] as bigint;
      const rj = remainders[j] as bigint;
      if (ri !== rj) return ri > rj ? -1 : 1;
      return i - j;
    });
  for (const index of order) {
    if (leftover === 0) break;
    shares[index] = (shares[index] as bigint) + 1n;
    leftover -= 1;
  }
  return shares.map((share) => cents(amount < 0 ? -Number(share) : Number(share)));
}

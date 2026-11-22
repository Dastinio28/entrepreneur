/**
 * Small state helpers shared by every season module: journal posting, id allocation and the
 * single place where the season RNG stream is advanced.
 */
import type { JournalEntryDraft, Tick } from '../../../../shared/models/index.ts';
import type { TransactionType } from '../../../../shared/constants/transaction-types.ts';
import { postEntry, toEntry } from '../finance/ledger.ts';
import { fromState } from '../random/prng.ts';
import type { Rng } from '../random/prng.ts';
import type { SeasonState } from './state.ts';
import { TICKS_PER_DAY } from './state.ts';

export type Line = JournalEntryDraft['lines'][number];

export function line(entityId: string, code: number, debit: number, credit: number): Line {
  return { entityId, accountCode: code, debitCents: debit, creditCents: credit } as Line;
}

export function tickOf(state: SeasonState): Tick {
  return (state.day * TICKS_PER_DAY + (state.hour ?? 0)) as Tick;
}

export function post(state: SeasonState, draft: JournalEntryDraft): void {
  state.ledger = postEntry(state.ledger, toEntry(state.ledger, draft));
}

export function entry(state: SeasonState, type: TransactionType, memo: string, lines: Line[]): void {
  post(state, { tick: tickOf(state), type, memo, causeId: null, lines } as JournalEntryDraft);
}

export function newId(state: SeasonState, prefix: string): string {
  state.nextId += 1;
  return `${prefix}_${state.nextId}`;
}

export function roundDiv(n: number, d: number): number {
  return Math.round(n / d);
}

export function withRng<T>(state: SeasonState, fn: (rng: Rng) => T): T {
  const rng = fromState(state.rng);
  const out = fn(rng);
  state.rng = rng.getState();
  return out;
}

/**
 * Equity financing v1 (ECONOMY_RULES 18.1–18.3, data/investors/archetypes.json).
 * A request is evaluated at once against the archetype's hard requirements and weighted
 * criteria; a successful evaluation creates an offer valid 14 days. Accepting posts an
 * EQUITY_ROUND (cash in, share premium) and dilutes the founder. Bank loans are not simulated yet.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import type { JournalEntryDraft, Tick } from '../../../../shared/models/index.ts';
import { postEntry, toEntry } from '../finance/ledger.ts';
import { incomeStatement } from '../finance/statements.ts';
import { productsOf } from './queries.ts';
import { companyKpis } from './ranking.ts';
import type { Company, SeasonState } from './state.ts';

export interface Archetype {
  readonly id: string;
  readonly displayName: string;
  readonly amountMinCents: number;
  readonly amountMaxCents: number;
  readonly preMoneyDiscountBp: number;
  readonly maxStakeBp: number;
  readonly requirements: {
    readonly requiresLiveProduct: boolean;
    readonly minMrrCents: number;
    readonly minMrrGrowthBp: number | null;
    readonly maxMonthlyChurnBp: number | null;
    readonly minGrossMarginBp: number | null;
  };
  readonly minScoreBp: number;
  readonly criteria: readonly { readonly metric: string; readonly weightBp: number; readonly floor: number; readonly ceiling: number }[];
}

let archetypes: Archetype[] | undefined;

export function investorArchetypes(): readonly Archetype[] {
  if (archetypes === undefined) {
    const file = join(import.meta.dirname, '..', '..', '..', '..', 'data', 'investors', 'archetypes.json');
    archetypes = (JSON.parse(readFileSync(file, 'utf8')) as { archetypes: Archetype[] }).archetypes;
  }
  return archetypes;
}

export const OFFER_VALIDITY_DAYS = 14;

export interface FinancingMetrics {
  readonly mrrCents: number;
  readonly mrrGrowthBp: number;
  readonly monthlyChurnBp: number;
  readonly grossMarginBp: number;
  readonly teamSize: number;
  readonly marketShareBp: number;
  readonly runwayMonths: number;
}

export function financingMetrics(state: SeasonState, company: Company): FinancingMetrics {
  const k = companyKpis(state, company);
  const from = Math.max(0, state.day - 180) * 24;
  const is = incomeStatement(state.ledger, company.id, from, state.day * 24 + 23);
  const grossMarginBp = is.revenueCents > 0 ? Math.round((is.grossProfitCents * 10000) / is.revenueCents) : 0;
  return {
    mrrCents: k.mrrCents,
    mrrGrowthBp: k.momentumBp,
    monthlyChurnBp: k.churnBp,
    grossMarginBp,
    teamSize: company.employees.length + 1,
    marketShareBp: k.marketShareBp,
    runwayMonths: Math.min(99, k.runwayMonths),
  };
}

/** Weighted criteria score in bp; each criterion maps linearly from floor (0) to ceiling (1). */
export function criteriaScoreBp(a: Archetype, m: FinancingMetrics): number {
  let total = 0;
  for (const c of a.criteria) {
    const v = (m as unknown as Record<string, number>)[c.metric] ?? 0;
    const t = c.ceiling === c.floor ? 1 : (v - c.floor) / (c.ceiling - c.floor);
    total += c.weightBp * Math.max(0, Math.min(1, t));
  }
  return Math.round(total);
}

export type FinancingDecision =
  | { ok: true; preMoneyCents: number; stakeBp: number }
  | { ok: false; code: string; message: string };

export function evaluateRequest(state: SeasonState, company: Company, a: Archetype, amountCents: number): FinancingDecision {
  if (amountCents < a.amountMinCents || amountCents > a.amountMaxCents)
    return { ok: false, code: 'AMOUNT_RANGE', message: `${a.displayName} invests between €${a.amountMinCents / 100} and €${a.amountMaxCents / 100}` };
  const m = financingMetrics(state, company);
  const r = a.requirements;
  if (r.requiresLiveProduct && !productsOf(state, company).some((p) => p.status === 'live'))
    return { ok: false, code: 'NO_LIVE_PRODUCT', message: 'Investors want a live product' };
  if (m.mrrCents < r.minMrrCents) return { ok: false, code: 'MRR_TOO_LOW', message: `Needs at least €${r.minMrrCents / 100} of MRR` };
  if (r.minMrrGrowthBp !== null && m.mrrGrowthBp < r.minMrrGrowthBp) return { ok: false, code: 'GROWTH_TOO_LOW', message: 'Growth too low for this investor' };
  if (r.maxMonthlyChurnBp !== null && m.monthlyChurnBp > r.maxMonthlyChurnBp) return { ok: false, code: 'CHURN_TOO_HIGH', message: 'Churn too high for this investor' };
  if (r.minGrossMarginBp !== null && m.grossMarginBp < r.minGrossMarginBp) return { ok: false, code: 'MARGIN_TOO_LOW', message: 'Gross margin too low' };
  if (criteriaScoreBp(a, m) < a.minScoreBp) return { ok: false, code: 'NOT_CONVINCED', message: `${a.displayName} is not convinced yet` };
  const valuation = companyKpis(state, company).valuationCents;
  const preMoney = Math.floor((valuation * (10000 - a.preMoneyDiscountBp)) / 10000);
  if (preMoney <= 0) return { ok: false, code: 'NO_VALUATION', message: 'The company has no valuation yet' };
  const stakeBp = Math.ceil((amountCents * 10000) / (preMoney + amountCents));
  if (stakeBp > a.maxStakeBp) return { ok: false, code: 'STAKE_TOO_HIGH', message: `That amount would cost more than ${a.maxStakeBp / 100}% of the company` };
  return { ok: true, preMoneyCents: preMoney, stakeBp };
}

/** Posts the round and dilutes the founder: founder' = founder × (1 − stake). */
export function closeRound(state: SeasonState, company: Company, amountCents: number, stakeBp: number, investor: string): void {
  const draft = {
    tick: (state.day * 24 + (state.hour ?? 0)) as Tick,
    type: 'EQUITY_ROUND',
    memo: `Equity round — ${investor}`,
    causeId: null,
    lines: [
      { entityId: company.id, accountCode: ACCOUNTS.CASH.code, debitCents: amountCents, creditCents: 0 },
      { entityId: company.id, accountCode: ACCOUNTS.SHARE_PREMIUM.code, debitCents: 0, creditCents: amountCents },
    ],
  } as unknown as JournalEntryDraft;
  state.ledger = postEntry(state.ledger, toEntry(state.ledger, draft));
  company.founderStakeBp = Math.floor((company.founderStakeBp * (10000 - stakeBp)) / 10000);
}

/**
 * Season rankings (GDD / ECONOMY_RULES 23), computed only from server state and the ledger.
 * Valuation v1 = net assets + ARR × multiple (multiple from growth and churn), so debt and
 * unpaid bills lower the score instead of inflating it.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { balanceOf } from '../finance/ledger.ts';
import { cashOf, customersOf, monthlyBurnOf, mrrOf, productsOf } from './queries.ts';
import type { Company, SeasonState } from './state.ts';

export interface CompanyKpis {
  readonly companyId: string;
  readonly companyName: string;
  readonly participantId: string;
  readonly participantName: string;
  readonly kind: 'human' | 'ai';
  readonly status: Company['status'];
  readonly cashCents: number;
  readonly mrrCents: number;
  readonly customers: number;
  readonly netAssetsCents: number;
  readonly valuationCents: number;
  /** Annualised MRR growth over a sliding window of completed months; null until the data supports it. */
  readonly growthBp: number | null;
  /** 6-month MRR growth with a degenerate fallback: used by valuation and investor checks only, never shown. */
  readonly momentumBp: number;
  /** Operating margin over the last completed months; null until enough revenue and months exist. */
  readonly operatingMarginBp: number | null;
  readonly marketShareBp: number;
  readonly runwayMonths: number;
  readonly churnBp: number;
  readonly innovation: number;
  readonly payrollReliabilityBp: number;
  readonly founderStakeBp: number;
  readonly founderStakeValueCents: number;
}

export interface RankingRow extends CompanyKpis {
  readonly rank: number;
  readonly score: number;
}

export type SecondaryKey = 'highest_growth' | 'highest_profitability' | 'largest_market_share' | 'best_innovation' | 'best_financial_management';

export interface SecondaryEntry {
  readonly participantId: string;
  readonly companyName: string;
  /** Raw metric, or null when the company is below the data threshold ("n/a"). */
  readonly value: number | null;
  /** Human readable, unit included ("+34.2%/yr", "12.5%", "412 pts", "n/a"). */
  readonly display: string;
  readonly unit: string;
}

export interface SeasonRankings {
  readonly day: number;
  readonly overall: readonly RankingRow[];
  readonly secondary: Readonly<Record<SecondaryKey, readonly SecondaryEntry[]>>;
}

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

/** Completed months of history needed before the financial management score is shown. */
export const MIN_MONTHS_FOR_FINANCIAL_SCORE = 3;

/**
 * Financial management score, 0 to 1000, continuous so companies rarely tie (ECONOMY_RULES 23.5).
 * It rewards four habits, each on a smooth scale: a cash cushion measured in months of costs
 * (diminishing returns, 350 points), a healthy operating margin over the last months (250), revenue
 * that covers the cost base (200) and reliability: payroll paid on time, no arrears, little debt
 * against what the company holds (200). `null` until enough months exist.
 */
export function financialManagementScore(state: SeasonState, company: Company, k: CompanyKpis): number | null {
  if (company.history.length < MIN_MONTHS_FOR_FINANCIAL_SCORE) return null;
  const cost = Math.max(1, monthlyBurnOf(state, company));
  const coverageMonths = clamp(k.cashCents / cost, 0, 36);
  const liquidity = (350 * Math.log1p(coverageMonths)) / Math.log1p(36);
  const margin = clamp(k.operatingMarginBp ?? -5000, -5000, 5000);
  const profitability = (250 * (margin + 5000)) / 10000;
  const efficiency = (200 * clamp(k.mrrCents / cost, 0, 2)) / 2;
  const debt = company.loans.reduce((n, l) => n + l.outstandingCents, 0);
  const debtLoad = clamp(debt / Math.max(1, k.cashCents + k.mrrCents * 6), 0, 1);
  const reliability = (150 * k.payrollReliabilityBp) / 10000 + (company.payrollOverdueSinceDay === null ? 50 * (1 - debtLoad) : 0);
  // One decimal: companies with near-identical books must not tie on rounding alone.
  return Math.round((liquidity + profitability + efficiency + reliability) * 10) / 10;
}

/** Completed months needed before growth and margin are shown (below this they read "n/a"). */
export const MIN_MONTHS_FOR_GROWTH = 4;
export const MIN_MONTHS_FOR_MARGIN = 3;
/** Sliding windows of completed months. */
export const GROWTH_WINDOW_MONTHS = 6;
export const MARGIN_WINDOW_MONTHS = 6;
/** MRR floor of the growth window start (€500) and revenue floor of the margin window (€1,000). */
export const MIN_MRR_FOR_GROWTH_CENTS = 50_000;
export const MIN_REVENUE_FOR_MARGIN_CENTS = 100_000;
const MAX_ANNUAL_GROWTH_BP = 50_000;

/** Annualised growth between two completed months, or null when the window is too short or too small. */
export function windowedGrowthBp(company: Company): number | null {
  const h = company.history;
  const months = Math.min(GROWTH_WINDOW_MONTHS, h.length - 1);
  if (months < MIN_MONTHS_FOR_GROWTH - 1) return null;
  const past = h[h.length - 1 - months]!;
  const now = h[h.length - 1]!;
  if (past.mrrCents < MIN_MRR_FOR_GROWTH_CENTS) return null;
  const annual = Math.pow(now.mrrCents / past.mrrCents, 12 / months) - 1;
  return clamp(Math.round(annual * 10000), -10000, MAX_ANNUAL_GROWTH_BP);
}

/** Operating margin over the last completed months, or null when there is too little data. */
export function windowedMarginBp(company: Company): number | null {
  const window = company.history.slice(-MARGIN_WINDOW_MONTHS);
  if (window.length < MIN_MONTHS_FOR_MARGIN) return null;
  const revenue = window.reduce((n, s) => n + s.revenueCents, 0);
  if (revenue < MIN_REVENUE_FOR_MARGIN_CENTS) return null;
  const opProfit = window.reduce((n, s) => n + s.operatingProfitCents, 0);
  return clamp(Math.round((opProfit * 10000) / revenue), -20000, 10000);
}

export function companyKpis(state: SeasonState, company: Company): CompanyKpis {
  const owner = state.participants.find((p) => p.id === company.ownerId)!;
  const id = company.id;
  const assets = cashOf(state, id) + balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code);
  const liabilities =
    balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_PAYABLE.code) +
    balanceOf(state.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code) +
    balanceOf(state.ledger, id, ACCOUNTS.INCOME_TAX_PAYABLE.code) +
    balanceOf(state.ledger, id, ACCOUNTS.LOANS_PAYABLE.code);
  const netAssets = assets - liabilities;
  const mrr = company.status === 'active' ? mrrOf(state, company) : 0;
  const h = company.history;
  const past = h.length >= 7 ? h[h.length - 7]! : h[0];
  const momentumBp = past && past.mrrCents >= 50_000 ? Math.round(((mrr - past.mrrCents) * 10000) / past.mrrCents) : mrr > 0 ? 10000 : 0;
  const growthBp = windowedGrowthBp(company);
  const window = h.slice(-6);
  const operatingMarginBp = windowedMarginBp(company);
  const customersStart = window.length > 0 ? window.reduce((n, s) => n + s.customers, 0) / window.length : 0;
  const churned = window.reduce((n, s) => n + s.churnedCustomers, 0);
  const churnBp = customersStart > 0 ? Math.round((churned * 10000) / (customersStart * Math.max(1, window.length))) : 0;
  let marketMrr = 0;
  for (const p of state.products) if (p.status !== 'retired') for (const s of SEGMENT_IDS) marketMrr += p.customers[s] * p.priceCents;
  const marketShareBp = marketMrr > 0 ? Math.round((mrr * 10000) / marketMrr) : 0;
  const burn = monthlyBurnOf(state, company) - mrr;
  const runwayMonths = burn <= 0 ? 99 : clamp(cashOf(state, id) / burn, 0, 99);
  const growthTerm = clamp(momentumBp / 5, -1000, 5000);
  const churnTerm = clamp((300 - churnBp) * 5, -2000, 1500);
  const multipleMilli = clamp(3000 + growthTerm + churnTerm, 1000, 12000);
  const valuation = company.status === 'active' ? Math.max(0, netAssets + Math.round((mrr * 12 * multipleMilli) / 1000)) : 0;
  const quality = productsOf(state, company).reduce((n, p) => Math.max(n, p.quality), 0);
  const onTime = window.length === 0 ? 10000 : Math.round((window.filter((s) => s.payrollPaidOnTime).length * 10000) / window.length);
  return {
    companyId: id,
    companyName: company.name,
    participantId: owner.id,
    participantName: owner.name,
    kind: owner.kind,
    status: company.status,
    cashCents: cashOf(state, id),
    mrrCents: mrr,
    customers: company.status === 'active' ? customersOf(state, company) : 0,
    netAssetsCents: netAssets,
    valuationCents: valuation,
    growthBp,
    momentumBp,
    operatingMarginBp,
    marketShareBp,
    runwayMonths: Math.round(runwayMonths * 10) / 10,
    churnBp,
    innovation: quality + Math.min(200, company.firstToMarketCount * 100),
    payrollReliabilityBp: onTime,
    founderStakeBp: company.founderStakeBp,
    founderStakeValueCents: Math.floor((valuation * company.founderStakeBp) / 10000),
  };
}

/** Overall score 0–1000 with the weights of shared/rules/ranking.json. */
function score(k: CompanyKpis, maxValuation: number): number {
  const valuation = maxValuation > 0 ? (k.founderStakeValueCents * 1000) / maxValuation : 0;
  const margin = k.operatingMarginBp ?? -10000;
  const profitability = clamp(((margin + 5000) * 1000) / 8000, 0, 1000);
  const growth = clamp((((k.growthBp ?? 0) + 2000) * 1000) / 52000, 0, 1000);
  const share = k.marketShareBp / 10;
  const stability = 0.4 * clamp((k.runwayMonths * 1000) / 12, 0, 1000) + 0.3 * (k.payrollReliabilityBp / 10) + 0.3 * (k.netAssetsCents >= 0 ? 1000 : 300);
  const sustainability = 0.5 * clamp(1000 - k.churnBp / 5, 0, 1000) + 0.5 * (margin >= 0 ? 1000 : clamp(1000 + margin / 10, 0, 1000));
  return Math.round(0.3 * valuation + 0.2 * profitability + 0.15 * growth + 0.15 * share + 0.1 * stability + 0.1 * sustainability);
}

export function computeRankings(state: SeasonState): SeasonRankings {
  const kpis = state.companies.map((c) => companyKpis(state, c));
  const maxValuation = Math.max(0, ...kpis.map((k) => k.founderStakeValueCents));
  const rows = kpis.map((k) => ({ ...k, score: k.status === 'bankrupt' ? 0 : score(k, maxValuation) }));
  rows.sort(
    (a, b) =>
      Number(a.status === 'bankrupt') - Number(b.status === 'bankrupt') ||
      b.score - a.score ||
      b.valuationCents - a.valuationCents ||
      a.participantId.localeCompare(b.participantId),
  );
  const overall = rows.map((r, i) => ({ ...r, rank: i + 1 }));
  const financialScore = (k: CompanyKpis) => financialManagementScore(state, state.companies.find((c) => c.id === k.companyId)!, k);
  const hasLiveProduct = (k: CompanyKpis) => state.products.some((p) => p.companyId === k.companyId && p.status === 'live');
  const top = (metric: (k: CompanyKpis) => number | null, show: (v: number) => string, unit: string): SecondaryEntry[] =>
    kpis
      .filter((k) => k.status === 'active')
      .map((k) => ({ k, v: metric(k) }))
      .sort((a, b) => Number(a.v === null) - Number(b.v === null) || (b.v ?? 0) - (a.v ?? 0) || a.k.companyId.localeCompare(b.k.companyId))
      .map(({ k, v }) => ({ participantId: k.participantId, companyName: k.companyName, value: v, display: v === null ? 'n/a' : show(v), unit }));
  const signed = (bp: number, suffix: string) => `${bp >= 0 ? '+' : '-'}${(Math.abs(bp) / 100).toFixed(1)}%${suffix}`;
  return {
    day: state.day,
    overall,
    secondary: {
      highest_growth: top((k) => k.growthBp, (v) => signed(v, '/yr'), '%/yr'),
      highest_profitability: top((k) => k.operatingMarginBp, (v) => signed(v, ''), '%'),
      largest_market_share: top((k) => (k.mrrCents > 0 ? k.marketShareBp : null), (v) => `${(v / 100).toFixed(1)}%`, '%'),
      best_innovation: top((k) => (hasLiveProduct(k) ? k.innovation : null), (v) => `${v} pts`, 'pts'),
      best_financial_management: top(financialScore, (v) => `${v.toFixed(1)} pts`, 'pts'),
    },
  };
}

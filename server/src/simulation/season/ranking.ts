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
  readonly growthBp: number;
  readonly operatingMarginBp: number;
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

export interface SeasonRankings {
  readonly day: number;
  readonly overall: readonly RankingRow[];
  readonly secondary: Readonly<Record<'highest_growth' | 'highest_profitability' | 'largest_market_share' | 'best_innovation' | 'best_financial_management', readonly { companyName: string; value: number }[]>>;
}

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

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
  const growthBp = past && past.mrrCents >= 50_000 ? Math.round(((mrr - past.mrrCents) * 10000) / past.mrrCents) : mrr > 0 ? 10000 : 0;
  const window = h.slice(-6);
  const revenue = window.reduce((n, s) => n + s.revenueCents, 0);
  const opProfit = window.reduce((n, s) => n + s.operatingProfitCents, 0);
  const operatingMarginBp = revenue >= 100_000 ? clamp(Math.round((opProfit * 10000) / revenue), -20000, 10000) : -10000;
  const customersStart = window.length > 0 ? window.reduce((n, s) => n + s.customers, 0) / window.length : 0;
  const churned = window.reduce((n, s) => n + s.churnedCustomers, 0);
  const churnBp = customersStart > 0 ? Math.round((churned * 10000) / (customersStart * Math.max(1, window.length))) : 0;
  let marketMrr = 0;
  for (const p of state.products) if (p.status !== 'retired') for (const s of SEGMENT_IDS) marketMrr += p.customers[s] * p.priceCents;
  const marketShareBp = marketMrr > 0 ? Math.round((mrr * 10000) / marketMrr) : 0;
  const burn = monthlyBurnOf(state, company) - mrr;
  const runwayMonths = burn <= 0 ? 99 : clamp(cashOf(state, id) / burn, 0, 99);
  const growthTerm = clamp(growthBp / 5, -1000, 5000);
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
  const profitability = clamp(((k.operatingMarginBp + 5000) * 1000) / 8000, 0, 1000);
  const growth = clamp(((k.growthBp + 2000) * 1000) / 22000, 0, 1000);
  const share = k.marketShareBp / 10;
  const stability = 0.4 * clamp((k.runwayMonths * 1000) / 12, 0, 1000) + 0.3 * (k.payrollReliabilityBp / 10) + 0.3 * (k.netAssetsCents >= 0 ? 1000 : 300);
  const sustainability = 0.5 * clamp(1000 - k.churnBp / 5, 0, 1000) + 0.5 * (k.operatingMarginBp >= 0 ? 1000 : clamp(1000 + k.operatingMarginBp / 10, 0, 1000));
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
  const top = (metric: (k: CompanyKpis) => number) =>
    [...kpis]
      .filter((k) => k.status === 'active')
      .sort((a, b) => metric(b) - metric(a) || a.companyId.localeCompare(b.companyId))
      .map((k) => ({ companyName: k.companyName, value: metric(k) }));
  return {
    day: state.day,
    overall,
    secondary: {
      highest_growth: top((k) => k.growthBp),
      highest_profitability: top((k) => k.operatingMarginBp),
      largest_market_share: top((k) => k.marketShareBp),
      best_innovation: top((k) => k.innovation),
      best_financial_management: top((k) => Math.round(k.payrollReliabilityBp / 10 + clamp(k.runwayMonths, 0, 24) * 20 + (k.netAssetsCents >= 0 ? 200 : 0))),
    },
  };
}

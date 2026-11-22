/**
 * Market simulation: prospects, multinomial-logit product choice, conversion and churn, plus the
 * monthly growth of segment size and quality expectations.
 */
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { catalog, segmentData } from './catalog.ts';
import { modifierBp } from './events.ts';
import { teamCount } from './people.ts';
import { founderSalesBp } from './founder-needs.ts';
import { companyById } from './queries.ts';
import { priceWarRivals } from './social-effects.ts';
import type { MarketGains } from './social-effects.ts';
import { socialRules } from '../world/world-data.ts';
import type { Company, Product, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

function salesEffectivenessBp(state: SeasonState, company: Company, segment: SegmentId, leadsPerDay: number): number {
  const sales = segmentData(segment).sales;
  if (sales.requirement === 'none') return 10000;
  // The founder sells too (ECONOMY_RULES 32.4): sales-manager equivalents from the closed day's work and client meetings.
  const founderBp = founderSalesBp(state, company.ownerId, state.day - 1);
  const capacityPerDay =
    founderBp === 0
      ? (teamCount(company, 'sales_manager') * sales.leadsPerManagerMonthly) / DAYS_PER_MONTH
      : ((teamCount(company, 'sales_manager') * 10000 + founderBp) * sales.leadsPerManagerMonthly) / (DAYS_PER_MONTH * 10000);
  const coverage = leadsPerDay <= 0 ? 1 : Math.min(1, capacityPerDay / leadsPerDay);
  return Math.floor(sales.unassistedConversionBp + (10000 - sales.unassistedConversionBp) * coverage);
}

/** Lowest live price of the companies at price war with this product's company in a segment, or null. */
function warRivalPrice(state: SeasonState, p: Product, s: SegmentId): number | null {
  const rivals = priceWarRivals(state, p.companyId, s);
  if (rivals.length === 0) return null;
  const prices = state.products.filter((x) => x.status === 'live' && rivals.includes(x.companyId) && x.segments.includes(s)).map((x) => x.priceCents);
  return prices.length === 0 ? null : Math.min(...prices);
}

/** Price war (ECONOMY_RULES 33.5): a dearer product loses customers faster, in proportion to the price gap. */
function priceWarChurnBp(state: SeasonState, p: Product, s: SegmentId, churnBp: number): number {
  const rival = warRivalPrice(state, p, s);
  if (rival === null || p.priceCents <= rival) return churnBp;
  const gapBp = Math.floor(((p.priceCents - rival) * 10000) / rival);
  return churnBp + Math.floor((churnBp * socialRules().priceWar.churnSensitivityBp * gapBp) / (10000 * 10000));
}

/** Market simulation for one day: prospects, multinomial-logit choice, conversion, churn. Returns the day's gains. */
export function runMarket(state: SeasonState): MarketGains {
  const gains: MarketGains = new Map();
  const fm = catalog();
  for (const s of SEGMENT_IDS) {
    const seg = segmentData(s);
    const m = state.market[s];
    const live = state.products.filter((p) => p.status === 'live' && p.segments.includes(s));
    const served = state.products.reduce((n, p) => n + p.customers[s], 0);
    const potential = Math.floor((m.potentialCustomers * (10000 + modifierBp(state, 'market_size', s))) / 10000);
    let pool = Math.max(0, potential - served);

    // Churn first (daily hazard from the monthly rate, quality-adjusted, clamped 0.4×–2×).
    for (const p of state.products) {
      if (p.customers[s] === 0) continue;
      const gap = p.quality - m.qualityExpectation;
      let churnBp = Math.round((seg.monthlyChurnBp * (10000 - (seg.churnQualitySensitivityBp * gap) / 100)) / 10000);
      churnBp = Math.round((churnBp * (10000 + modifierBp(state, 'churn', s))) / 10000);
      if (state.social !== undefined) churnBp = priceWarChurnBp(state, p, s, churnBp);
      churnBp = Math.max(Math.round(seg.monthlyChurnBp * 0.4), Math.min(seg.monthlyChurnBp * 2, churnBp));
      if (p.status !== 'live') churnBp = 10000; // a withdrawn product loses everyone over a month
      const dailyPpm = Math.round(1_000_000 * (1 - Math.pow(1 - churnBp / 10000, 1 / DAYS_PER_MONTH)));
      p.churnCarryMilli[s] += Math.floor((p.customers[s] * 1000 * dailyPpm) / 1_000_000);
      const lost = Math.min(p.customers[s], Math.floor(p.churnCarryMilli[s] / 1000));
      p.churnCarryMilli[s] -= lost * 1000;
      p.customers[s] -= lost;
      p.lostThisMonth += lost;
      pool += lost;
    }
    if (live.length === 0 || pool === 0) continue;

    const flowMilli = Math.round((pool * 1000 * seg.monthlyProspectBp * (10000 + modifierBp(state, 'segment_demand', s))) / (10000 * 10000 * DAYS_PER_MONTH));
    const sens = (seg.priceSensitivityMilli * (10000 + modifierBp(state, 'price_sensitivity', s))) / 10000 / 1000;
    const weights = live.map((p) => {
      const war = state.social !== undefined && priceWarRivals(state, p.companyId, s).length > 0;
      const pSens = war ? (sens * (10000 + socialRules().priceWar.priceSensitivityBp)) / 10000 : sens;
      let u = -pSens * Math.log(p.priceCents / seg.referencePriceCents) + ((seg.qualitySlopeMilli / 1000) * (p.quality - m.qualityExpectation)) / 100;
      if (m.firstLiveProductId === p.id && m.firstLiveDay !== null) {
        u += (fm.firstMoverUtilityMilli / 1000) * Math.max(0, 1 - (state.day - m.firstLiveDay) / fm.firstMoverDurationDays);
      }
      return (p.awarenessBp[s] / 10000) * Math.exp(u);
    });
    const w0 = (10000 - seg.baseConversionBp) / seg.baseConversionBp;
    const total = w0 + weights.reduce((n, w) => n + w, 0);
    let gainedTotal = 0;
    live.forEach((p, i) => {
      const ppm = Math.floor((weights[i]! / total) * 1_000_000);
      const company = companyById(state, p.companyId)!;
      const leadsPerDay = (flowMilli / 1000) * (p.awarenessBp[s] / 10000);
      const eff = salesEffectivenessBp(state, company, s, leadsPerDay);
      p.acquireCarryMilli[s] += Math.round((Math.round((flowMilli * ppm) / 1_000_000) * eff) / 10000);
      let gained = Math.floor(p.acquireCarryMilli[s] / 1000);
      gained = Math.min(gained, pool - gainedTotal);
      p.acquireCarryMilli[s] -= gained * 1000;
      p.customers[s] += gained;
      p.gainedThisMonth += gained;
      gainedTotal += gained;
      if (gained > 0) {
        const byCompany = gains.get(p.companyId) ?? {};
        byCompany[s] = (byCompany[s] ?? 0) + gained;
        gains.set(p.companyId, byCompany);
      }
    });
  }
  return gains;
}

/** Month-end drift of each segment: potential customers grow, quality expectations rise. */
export function growMarket(state: SeasonState): void {
  for (const s of SEGMENT_IDS) {
    const seg = segmentData(s);
    const m = state.market[s];
    m.potentialCustomers += Math.round((m.potentialCustomers * Math.round(seg.potentialGrowthAnnualBp / 12)) / 10000);
    m.qualityExpectation += Math.round((seg.qualityExpectationDriftPerMonth * (10000 + modifierBp(state, 'quality_expectation', null))) / 10000);
  }
}

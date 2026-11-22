/**
 * Market simulation: prospects, multinomial-logit product choice, conversion and churn, plus the
 * monthly growth of segment size and quality expectations.
 */
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { catalog, segmentData } from './catalog.ts';
import { modifierBp } from './events.ts';
import { teamCount } from './people.ts';
import { companyById } from './queries.ts';
import type { Company, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

function salesEffectivenessBp(company: Company, segment: SegmentId, leadsPerDay: number): number {
  const sales = segmentData(segment).sales;
  if (sales.requirement === 'none') return 10000;
  const capacityPerDay = (teamCount(company, 'sales_manager') * sales.leadsPerManagerMonthly) / DAYS_PER_MONTH;
  const coverage = leadsPerDay <= 0 ? 1 : Math.min(1, capacityPerDay / leadsPerDay);
  return Math.floor(sales.unassistedConversionBp + (10000 - sales.unassistedConversionBp) * coverage);
}

/** Market simulation for one day: prospects, multinomial-logit choice, conversion, churn. */
export function runMarket(state: SeasonState): void {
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
      let u = -sens * Math.log(p.priceCents / seg.referencePriceCents) + ((seg.qualitySlopeMilli / 1000) * (p.quality - m.qualityExpectation)) / 100;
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
      const eff = salesEffectivenessBp(company, s, leadsPerDay);
      p.acquireCarryMilli[s] += Math.round((Math.round((flowMilli * ppm) / 1_000_000) * eff) / 10000);
      let gained = Math.floor(p.acquireCarryMilli[s] / 1000);
      gained = Math.min(gained, pool - gainedTotal);
      p.acquireCarryMilli[s] -= gained * 1000;
      p.customers[s] += gained;
      p.gainedThisMonth += gained;
      gainedTotal += gained;
    });
  }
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

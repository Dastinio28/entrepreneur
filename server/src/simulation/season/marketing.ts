/**
 * Marketing: daily spend and the awareness it builds per segment (with word of mouth and decay).
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { segmentData } from './catalog.ts';
import { modifierBp } from './events.ts';
import { entry, line } from './helpers.ts';
import { cashOf, productivityBp, productsOf } from './queries.ts';
import { coMarketingDailyCents } from './social-effects.ts';
import type { Company, SeasonState } from './state.ts';

function marketingEfficiencyBp(state: SeasonState, company: Company): number {
  // Diminishing returns: boost = max · P / (P + half), P = summed productivity of specialists.
  const p = company.employees.filter((e) => e.role === 'marketing_specialist').reduce((n, e) => n + productivityBp(e), 0);
  const boost = Math.floor((10000 * p) / (p + 15000));
  return boost + modifierBp(state, 'marketing_efficiency', null);
}

export function spendMarketing(state: SeasonState, company: Company): void {
  const effBp = 10000 + marketingEfficiencyBp(state, company);
  const products = productsOf(state, company);
  // Co-marketing partnerships (ECONOMY_RULES 33.3) add spend equivalents that cost nothing today (paid upfront).
  const bonus = coMarketingDailyCents(state, company.id);
  const bonusPerProduct = products.length > 0 ? Math.floor(bonus / products.length) : 0;
  for (const p of products) {
    let paid = 0;
    if (p.marketingDailyCents > 0 && cashOf(state, company.id) >= p.marketingDailyCents) {
      paid = p.marketingDailyCents;
      entry(state, 'MARKETING_SPEND', `Marketing ${p.name}`, [
        line(company.id, ACCOUNTS.MARKETING.code, paid, 0),
        line(company.id, ACCOUNTS.CASH.code, 0, paid),
      ]);
    }
    const perSegment = Math.floor((paid + bonusPerProduct) / p.segments.length);
    for (const s of SEGMENT_IDS) {
      const seg = segmentData(s);
      const a = p.awarenessBp[s];
      const targeted = p.segments.includes(s);
      const spendEff = targeted ? Math.floor((perSegment * effBp) / 10000) : 0;
      const gain = spendEff > 0 ? Math.round((seg.awareness.maxDailyGainBp * spendEff) / (spendEff + seg.awareness.halfSaturationDailySpendCents)) : 0;
      const wom = Math.min(
        seg.awareness.wordOfMouthCapBp,
        Math.floor((p.customers[s] * seg.awareness.wordOfMouthMilliBpPerCustomer * (5000 + 10 * p.quality)) / (1000 * 10000)),
      );
      const next = a - Math.round((a * seg.awareness.decayDailyBp) / 10000) + Math.round(((10000 - a) * (gain + wom)) / 10000);
      p.awarenessBp[s] = Math.max(0, Math.min(10000, next));
    }
  }
}

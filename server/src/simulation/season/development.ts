/**
 * Product development: daily output of the founder, developers and outsourcing becomes quality.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { catalog, qualityFromPoints } from './catalog.ts';
import { modifierBp } from './events.ts';
import { entry, line } from './helpers.ts';
import { outsourcedDaily } from './outsourcing.ts';
import { cashOf, productivityBp, productsOf } from './queries.ts';
import { founderDevMilli } from './founder-needs.ts';
import { DEV_BASE_MILLI_PER_DAY, FOUNDER_DEV_MILLI_PER_DAY } from './rules.ts';
import type { Company, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

export function developProducts(state: SeasonState, company: Company): void {
  const live = productsOf(state, company);
  if (live.length === 0) return;
  // The founder's share depends on the hours they really worked (ECONOMY_RULES 32.4); flat in daily-only runs.
  let output = founderDevMilli(state, company.ownerId, FOUNDER_DEV_MILLI_PER_DAY);
  const out = outsourcedDaily(company.outsourcedMonthlyCents ?? 0);
  if (out.cents > 0 && cashOf(state, company.id) >= out.cents) {
    entry(state, 'OUTSOURCED_DEVELOPMENT', 'Outsourced development', [
      line(company.id, ACCOUNTS.OUTSOURCED_DEVELOPMENT.code, out.cents, 0),
      line(company.id, ACCOUNTS.CASH.code, 0, out.cents),
    ]);
    output += out.milli;
  }
  for (const e of company.employees) if (e.role === 'developer') output += Math.floor((DEV_BASE_MILLI_PER_DAY * productivityBp(e)) / 10000);
  const share = Math.floor(output / live.length);
  const obsBp = catalog().product.obsolescenceMonthlyBp * (10000 + modifierBp(state, 'obsolescence', null));
  for (const p of live) {
    const loss = Math.round((p.devMilli * obsBp) / (DAYS_PER_MONTH * 10000 * 10000));
    p.devMilli = Math.max(0, p.devMilli - loss + share);
    p.quality = qualityFromPoints(Math.floor(p.devMilli / 1000));
  }
}

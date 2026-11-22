/**
 * Season clock: advances the authoritative simulation by one game day.
 */
import { developProducts } from './development.ts';
import { updateEvents } from './events.ts';
import { withRng } from './helpers.ts';
import { growMarket, runMarket } from './market.ts';
import { spendMarketing } from './marketing.ts';
import { monthlyClose } from './monthly-close.ts';
import { motivationDrift, refreshCandidates } from './people.ts';
import { productsOf } from './queries.ts';
import { BANKRUPTCY_DAYS } from './rules.ts';
import type { Company, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

function checkBankruptcy(state: SeasonState, company: Company): void {
  if (company.payrollOverdueSinceDay === null || state.day - company.payrollOverdueSinceDay < BANKRUPTCY_DAYS) return;
  company.status = 'bankrupt';
  company.employees = [];
  for (const p of productsOf(state, company)) {
    p.status = 'retired';
    p.marketingDailyCents = 0;
  }
  state.news.push({ day: state.day, text: `${company.name} went bankrupt.` });
}

/**
 * Advances the season by one day. Commands for the day must be applied before calling it.
 * Order: events, churn and acquisition, marketing and awareness, development, monthly close,
 * candidate pool, bankruptcy; at the last day the season ends.
 */
export function stepDay(state: SeasonState): void {
  if (state.status !== 'running') return;
  state.day += 1;
  withRng(state, (rng) => updateEvents(state, rng));
  runMarket(state);
  const active = state.companies.filter((c) => c.status === 'active');
  for (const c of active) {
    spendMarketing(state, c);
    developProducts(state, c);
    motivationDrift(c);
  }
  if (state.day % DAYS_PER_MONTH === 0) {
    for (const c of active) monthlyClose(state, c);
    growMarket(state);
  }
  for (const c of active) {
    checkBankruptcy(state, c);
    c.offers = c.offers.filter((o) => o.expiresDay > state.day);
  }
  withRng(state, (rng) => refreshCandidates(state, rng));
  if (state.news.length > 200) state.news = state.news.slice(-200);
  if (state.day >= state.endDay) state.status = 'ended';
}

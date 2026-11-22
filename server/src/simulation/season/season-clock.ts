/**
 * Season clock: advances the authoritative simulation by one game day.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { balanceOf } from '../finance/ledger.ts';
import { developProducts } from './development.ts';
import { updateEvents } from './events.ts';
import { entry, line, withRng } from './helpers.ts';
import { resolveHireOffers, sweepHireOffers } from './hiring.ts';
import { growMarket, runMarket } from './market.ts';
import { spendMarketing } from './marketing.ts';
import { monthlyClose } from './monthly-close.ts';
import { checkCompanyAlerts, notify, notifyCompany } from './notifications.ts';
import { motivationDrift, refreshCandidates } from './people.ts';
import { cashOf, productsOf } from './queries.ts';
import { computeRankings } from './ranking.ts';
import { BANKRUPTCY_DAYS } from './rules.ts';
import { settleFounderLoans } from './commands-founder-loan.ts';
import { settlePartnerships } from './commands-partnership.ts';
import { applyReferrals, applySmears, expireHostile, resolvePoaches } from './social-effects.ts';
import type { Company, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

/** Daily retry of unpaid payroll: whatever cash the company has goes to the arrears (ECONOMY_RULES 21). */
function settleArrears(state: SeasonState, company: Company): void {
  if (company.payrollOverdueSinceDay === null) return;
  const owed = balanceOf(state.ledger, company.id, ACCOUNTS.ACCRUED_PAYROLL.code);
  const paid = Math.min(owed, cashOf(state, company.id));
  if (paid <= 0) return;
  entry(state, 'PAYROLL_PAYMENT', 'Payroll arrears paid', [line(company.id, ACCOUNTS.ACCRUED_PAYROLL.code, paid, 0), line(company.id, ACCOUNTS.CASH.code, 0, paid)]);
  if (paid === owed) {
    company.payrollOverdueSinceDay = null;
    notifyCompany(state, company, { kind: 'payroll_missed', severity: 'info', title: 'Payroll arrears cleared', body: `${company.name} paid the overdue salaries. The insolvency clock has stopped.` });
  }
}

function checkBankruptcy(state: SeasonState, company: Company): void {
  if (company.payrollOverdueSinceDay === null || state.day - company.payrollOverdueSinceDay < BANKRUPTCY_DAYS) return;
  company.status = 'bankrupt';
  company.employees = [];
  for (const p of productsOf(state, company)) {
    p.status = 'retired';
    p.marketingDailyCents = 0;
  }
  state.news.push({ day: state.day, text: `${company.name} went bankrupt.` });
  notifyCompany(state, company, {
    kind: 'bankruptcy',
    severity: 'critical',
    title: 'Bankruptcy',
    body: `${company.name} could not pay its obligations for ${BANKRUPTCY_DAYS} days and is bankrupt. Products are retired and staff have left.`,
  });
}

/** Season-end reminders and the final notification (humans only). */
function seasonCalendarNotices(state: SeasonState): void {
  const left = state.endDay - state.day;
  const humans = state.participants.filter((p) => p.kind === 'human');
  if (left === 30 || left === 7) {
    for (const p of humans) {
      notify(state, p.id, {
        kind: 'season_ending',
        severity: left === 7 ? 'warning' : 'info',
        title: left === 7 ? 'Final week of the season' : 'One month left',
        body: `The season ends in ${left} days. Final rankings use the last months of results.`,
      });
    }
  }
  if (state.status === 'ended') {
    const overall = computeRankings(state).overall;
    for (const p of humans) {
      const row = overall.find((r) => r.participantId === p.id);
      notify(state, p.id, {
        kind: 'season_ended',
        severity: 'info',
        title: 'The season is over',
        body: row === undefined ? 'The season has ended. You did not found a company.' : `You finished ${row.rank} of ${overall.length} with ${row.companyName}.`,
      });
    }
  }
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
  applyReferrals(state, runMarket(state));
  const active = state.companies.filter((c) => c.status === 'active');
  for (const c of active) {
    spendMarketing(state, c);
    developProducts(state, c);
    motivationDrift(c);
  }
  applySmears(state);
  if (state.day % DAYS_PER_MONTH === 0) {
    for (const c of active) monthlyClose(state, c);
    growMarket(state);
  }
  for (const c of active) {
    settleArrears(state, c);
    checkBankruptcy(state, c);
    const expired = c.offers.filter((o) => o.expiresDay <= state.day);
    c.offers = c.offers.filter((o) => o.expiresDay > state.day);
    for (const o of expired) {
      notifyCompany(state, c, { kind: 'investor_offer_expired', severity: 'info', title: 'Investor offer expired', body: `The offer from ${o.investorName} lapsed without an answer.` });
    }
    checkCompanyAlerts(state, c);
  }
  if (state.social !== undefined) {
    settlePartnerships(state);
    settleFounderLoans(state);
    resolvePoaches(state);
    expireHostile(state);
  }
  resolveHireOffers(state);
  withRng(state, (rng) => refreshCandidates(state, rng));
  sweepHireOffers(state);
  if (state.news.length > 200) state.news = state.news.slice(-200);
  if (state.day >= state.endDay) state.status = 'ended';
  seasonCalendarNotices(state);
}

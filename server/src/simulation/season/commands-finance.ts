/**
 * Financing commands: investor requests and offers, and the revenue-backed bank loan.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { fail } from './command-types.ts';
import type { Command, CommandResult } from './command-types.ts';
import { closeRound, evaluateRequest, investorArchetypes, OFFER_VALIDITY_DAYS } from './financing.ts';
import { entry, line, newId } from './helpers.ts';
import { notifyCompany } from './notifications.ts';
import { mrrOf } from './queries.ts';
import { LOAN_ANNUAL_RATE_BP, LOAN_MAX_MRR_MULTIPLE, LOAN_MAX_PRINCIPAL_CENTS, LOAN_MIN_PRINCIPAL_CENTS, LOAN_TERM_MONTHS } from './rules.ts';
import type { Company, SeasonState } from './state.ts';

type Of<T extends Command['type']> = Extract<Command, { type: T }>;

export function requestFinancing(state: SeasonState, company: Company, cmd: Of<'REQUEST_FINANCING'>): CommandResult {
  const archetype = investorArchetypes().find((a) => a.id === cmd.archetypeId);
  if (archetype === undefined) return fail('UNKNOWN_INVESTOR', 'Unknown investor type');
  if (company.offers.some((o) => o.archetypeId === archetype.id)) return fail('OFFER_PENDING', 'An offer from this investor is already waiting');
  const decision = evaluateRequest(state, company, archetype, cmd.amountCents);
  if (!decision.ok) return decision;
  const offerId = newId(state, 'offer');
  company.offers.push({
    id: offerId,
    archetypeId: archetype.id,
    investorName: archetype.displayName,
    amountCents: cmd.amountCents,
    preMoneyCents: decision.preMoneyCents,
    stakeBp: decision.stakeBp,
    expiresDay: state.day + OFFER_VALIDITY_DAYS,
  });
  notifyCompany(state, company, {
    kind: 'investor_offer',
    severity: 'info',
    title: `${archetype.displayName} made an offer`,
    body: `€${Math.round(cmd.amountCents / 100).toLocaleString('en-GB')} for ${(decision.stakeBp / 100).toFixed(1)}% of the company. Answer within ${OFFER_VALIDITY_DAYS} days or it lapses.`,
  });
  return { ok: true, id: offerId, message: `${archetype.displayName} offers €${Math.round(cmd.amountCents / 100).toLocaleString('en-GB')} for ${(decision.stakeBp / 100).toFixed(1)}%.` };
}

export function requestLoan(state: SeasonState, company: Company, cmd: Of<'REQUEST_LOAN'>): CommandResult {
  // The bank lends against recurring revenue: up to 6 months of MRR, €100,000 at most,
  // 24 monthly instalments at 8% a year, and never while payroll is overdue (limits in rules.ts, shown by view `rules.loans`).
  const outstanding = company.loans.reduce((n, l) => n + l.outstandingCents, 0);
  const limit = Math.min(LOAN_MAX_PRINCIPAL_CENTS, mrrOf(state, company) * LOAN_MAX_MRR_MULTIPLE) - outstanding;
  if (company.payrollOverdueSinceDay !== null) return fail('LOAN_REFUSED', 'The bank refuses while payroll is overdue');
  if (cmd.amountCents < LOAN_MIN_PRINCIPAL_CENTS) return fail('AMOUNT_RANGE', 'Minimum loan is €1,000');
  if (cmd.amountCents > limit) return fail('LOAN_REFUSED', `The bank lends up to ${Math.max(0, Math.floor(limit / 100))} € (6 months of MRR)`);
  const loan = { id: newId(state, 'loan'), principalCents: cmd.amountCents, outstandingCents: cmd.amountCents, annualRateBp: LOAN_ANNUAL_RATE_BP, termMonths: LOAN_TERM_MONTHS, monthsPaid: 0 };
  entry(state, 'LOAN_DRAWDOWN', 'Bank loan drawdown', [
    line(company.id, ACCOUNTS.CASH.code, loan.principalCents, 0),
    line(company.id, ACCOUNTS.LOANS_PAYABLE.code, 0, loan.principalCents),
  ]);
  company.loans.push(loan);
  return { ok: true, id: loan.id };
}

export function answerOffer(state: SeasonState, company: Company, cmd: Of<'ACCEPT_OFFER'> | Of<'DECLINE_OFFER'>): CommandResult {
  const offer = company.offers.find((o) => o.id === cmd.offerId);
  if (offer === undefined) return fail('UNKNOWN_OFFER', 'Offer expired or unknown');
  company.offers = company.offers.filter((o) => o.id !== offer.id);
  if (cmd.type === 'ACCEPT_OFFER') {
    closeRound(state, company, offer.amountCents, offer.stakeBp, offer.investorName);
    state.news.push({ day: state.day, text: `${company.name} raised ${Math.round(offer.amountCents / 100).toLocaleString('en-GB')} € from a ${offer.investorName}.` });
  }
  return { ok: true };
}

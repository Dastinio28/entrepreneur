/**
 * Loans between founders (ECONOMY_RULES 33.4): a friend lends personal or company cash to the
 * borrower's company; equal principal instalments every period with simple interest on the
 * outstanding balance; a missed instalment is a default (written off on both sides, relation and
 * reputation hit). Every posting is balanced per entity:
 * - drawdown: lender Dr 1300 Loans receivable / Cr 1000 Cash; borrower Dr 1000 Cash / Cr 2500 Loans payable;
 * - repayment: borrower Dr 2500 / Cr 1000; lender Dr 1000 / Cr 1300;
 * - interest: borrower Dr 7000 Interest expense / Cr 1000; lender Dr 1000 / Cr 4900 Other income
 *   (a person lender: Cr 3900 Owner equity);
 * - default: lender Dr 6700 Bad debt (person: 3900) / Cr 1300; borrower Dr 2500 / Cr 4900.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { socialRules } from '../world/world-data.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { activeCompanyOf } from './commands-partnership.ts';
import { isParticipant, otherParticipant } from './commands-social.ts';
import { entry, line, newId } from './helpers.ts';
import { notify } from './notifications.ts';
import { cashOf, companyById } from './queries.ts';
import { adjustReputation, adjustScore, areFriends, founderLabel, pushFeed, socialOf } from './social-state.ts';
import type { FounderLoan, Participant, SeasonState } from './state.ts';

type Of<T extends WorldCommand['type']> = Extract<WorldCommand, { type: T }>;

const eur = (cents: number) => `€${Math.round(cents / 100).toLocaleString('en-GB')}`;

export function offerFounderLoan(state: SeasonState, actor: Participant, cmd: Of<'OFFER_FOUNDER_LOAN'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  const borrowerCo = activeCompanyOf(state, target);
  if (borrowerCo === undefined) return fail('TARGET_NO_COMPANY', 'That founder has no active company to lend to');
  if (!areFriends(state, actor.id, target.id)) return fail('NOT_FRIENDS', 'You only lend to friends');
  const rules = socialRules().founderLoan;
  if (cmd.amountCents < rules.minCents || cmd.amountCents > rules.maxCents) return fail('INVALID_AMOUNT', `Amount: ${eur(rules.minCents)} to ${eur(rules.maxCents)}`);
  if (cmd.rateBp < 0 || cmd.rateBp > rules.maxRateBp) return fail('INVALID_RATE', `Annual rate: 0 to ${rules.maxRateBp / 100}%`);
  if (cmd.termDays < rules.minTermDays || cmd.termDays > rules.maxTermDays) return fail('INVALID_TERM', `Term: ${rules.minTermDays} to ${rules.maxTermDays} days`);
  const ownCo = activeCompanyOf(state, actor);
  const fromPersonal = cmd.fromPersonal ?? ownCo === undefined;
  if (!fromPersonal && ownCo === undefined) return fail('NO_COMPANY', 'You have no active company to lend from');
  const lenderEntityId = fromPersonal ? actor.personEntityId : ownCo!.id;
  if (cashOf(state, lenderEntityId) < cmd.amountCents) return fail('INSUFFICIENT_FUNDS', 'Not enough cash to lend that amount');
  const installments = Math.max(1, Math.floor(cmd.termDays / 30));
  const loan: FounderLoan = {
    id: newId(state, 'floan'),
    lenderId: actor.id,
    borrowerId: target.id,
    amountCents: cmd.amountCents,
    rateBp: cmd.rateBp,
    termDays: cmd.termDays,
    fromPersonal,
    lenderEntityId,
    borrowerCompanyId: borrowerCo.id,
    status: 'offered',
    outstandingCents: 0,
    installments,
    installmentsPaid: 0,
    expiresDay: state.day + rules.offerExpiresDays,
    startDay: null,
    nextDueDay: null,
  };
  socialOf(state).founderLoans.push(loan);
  notify(state, target.id, { kind: 'founder_loan', severity: 'info', title: 'Loan offer', body: `${founderLabel(actor.id)} offers to lend ${eur(cmd.amountCents)} at ${cmd.rateBp / 100}% a year over ${cmd.termDays} days.` });
  return { ok: true, id: loan.id, message: 'Loan offered.' };
}

export function respondFounderLoan(state: SeasonState, actor: Participant, cmd: Of<'RESPOND_FOUNDER_LOAN'>): CommandResult {
  const loan = socialOf(state).founderLoans.find((l) => l.id === cmd.loanId && l.borrowerId === actor.id);
  if (loan === undefined || loan.status !== 'offered' || loan.expiresDay <= state.day) return fail('NOT_FOUND', 'No open loan offer with that id');
  if (!cmd.accept) {
    loan.status = 'declined';
    return { ok: true, message: 'Loan offer declined.' };
  }
  const borrowerCo = companyById(state, loan.borrowerCompanyId);
  if (borrowerCo === undefined || borrowerCo.status !== 'active' || actor.companyId !== borrowerCo.id) return fail('NO_COMPANY', 'Your company is not active');
  if (cashOf(state, loan.lenderEntityId) < loan.amountCents) return fail('LENDER_CANNOT_PAY', 'The lender no longer has that cash');
  entry(state, 'FOUNDER_LOAN_DRAWDOWN', 'Loan between founders', [
    line(loan.lenderEntityId, ACCOUNTS.LOANS_RECEIVABLE.code, loan.amountCents, 0),
    line(loan.lenderEntityId, ACCOUNTS.CASH.code, 0, loan.amountCents),
    line(borrowerCo.id, ACCOUNTS.CASH.code, loan.amountCents, 0),
    line(borrowerCo.id, ACCOUNTS.LOANS_PAYABLE.code, 0, loan.amountCents),
  ]);
  loan.status = 'active';
  loan.outstandingCents = loan.amountCents;
  loan.startDay = state.day;
  loan.nextDueDay = state.day + Math.floor(loan.termDays / loan.installments);
  notify(state, loan.lenderId, { kind: 'founder_loan', severity: 'info', title: 'Loan accepted', body: `${founderLabel(actor.id)} accepted your loan of ${eur(loan.amountCents)}.` });
  return { ok: true, id: loan.id, message: `Loan received: ${eur(loan.amountCents)}.` };
}

function defaultLoan(state: SeasonState, loan: FounderLoan): void {
  const rules = socialRules();
  const owed = loan.outstandingCents;
  const lenderExpense = loan.fromPersonal ? ACCOUNTS.OWNER_EQUITY.code : ACCOUNTS.BAD_DEBT.code;
  entry(state, 'FOUNDER_LOAN_WRITE_OFF', 'Founder loan defaulted', [
    line(loan.lenderEntityId, lenderExpense, owed, 0),
    line(loan.lenderEntityId, ACCOUNTS.LOANS_RECEIVABLE.code, 0, owed),
    line(loan.borrowerCompanyId, ACCOUNTS.LOANS_PAYABLE.code, owed, 0),
    line(loan.borrowerCompanyId, ACCOUNTS.OTHER_INCOME.code, 0, owed),
  ]);
  loan.status = 'defaulted';
  loan.outstandingCents = 0;
  loan.nextDueDay = null;
  adjustScore(state, loan.lenderId, loan.borrowerId, rules.founderLoan.defaultRelation);
  adjustReputation(state, loan.borrowerId, rules.reputation.loanDefault);
  pushFeed(state, 'loan_default', `${founderLabel(loan.borrowerId)} defaulted on a loan from ${founderLabel(loan.lenderId)}.`);
  notify(state, loan.lenderId, { kind: 'founder_loan', severity: 'critical', title: 'Loan defaulted', body: `${founderLabel(loan.borrowerId)} missed a repayment; ${eur(owed)} is lost.` });
  notify(state, loan.borrowerId, { kind: 'founder_loan', severity: 'critical', title: 'Loan default', body: `You could not repay ${founderLabel(loan.lenderId)}. Your reputation suffers.` });
}

function payInstalment(state: SeasonState, loan: FounderLoan): void {
  const period = Math.floor(loan.termDays / loan.installments);
  const last = loan.installmentsPaid === loan.installments - 1;
  const principal = last ? loan.outstandingCents : Math.min(loan.outstandingCents, Math.ceil(loan.amountCents / loan.installments));
  const interest = Math.round((loan.outstandingCents * loan.rateBp * period) / (10_000 * 360));
  const borrower = companyById(state, loan.borrowerCompanyId);
  if (borrower === undefined || borrower.status !== 'active' || cashOf(state, borrower.id) < principal + interest) {
    defaultLoan(state, loan);
    return;
  }
  entry(state, 'FOUNDER_LOAN_REPAYMENT', 'Founder loan principal', [
    line(borrower.id, ACCOUNTS.LOANS_PAYABLE.code, principal, 0),
    line(borrower.id, ACCOUNTS.CASH.code, 0, principal),
    line(loan.lenderEntityId, ACCOUNTS.CASH.code, principal, 0),
    line(loan.lenderEntityId, ACCOUNTS.LOANS_RECEIVABLE.code, 0, principal),
  ]);
  if (interest > 0) {
    entry(state, 'FOUNDER_LOAN_INTEREST', 'Founder loan interest', [
      line(borrower.id, ACCOUNTS.INTEREST_EXPENSE.code, interest, 0),
      line(borrower.id, ACCOUNTS.CASH.code, 0, interest),
      line(loan.lenderEntityId, ACCOUNTS.CASH.code, interest, 0),
      line(loan.lenderEntityId, loan.fromPersonal ? ACCOUNTS.OWNER_EQUITY.code : ACCOUNTS.OTHER_INCOME.code, 0, interest),
    ]);
  }
  loan.outstandingCents -= principal;
  loan.installmentsPaid += 1;
  if (loan.outstandingCents === 0) {
    const rules = socialRules();
    loan.status = 'repaid';
    loan.nextDueDay = null;
    adjustScore(state, loan.lenderId, loan.borrowerId, rules.founderLoan.repaidRelation);
    adjustReputation(state, loan.borrowerId, rules.reputation.loanRepaid);
    notify(state, loan.lenderId, { kind: 'founder_loan', severity: 'info', title: 'Loan repaid', body: `${founderLabel(loan.borrowerId)} repaid your loan in full.` });
  } else {
    loan.nextDueDay = (loan.nextDueDay ?? state.day) + period;
  }
}

/** Daily: offers expire, instalments fall due. */
export function settleFounderLoans(state: SeasonState): void {
  for (const loan of socialOf(state).founderLoans) {
    if (loan.status === 'offered' && loan.expiresDay <= state.day) loan.status = 'expired';
    if (loan.status === 'active' && loan.nextDueDay !== null && loan.nextDueDay <= state.day) payInstalment(state, loan);
  }
  const social = socialOf(state);
  // Finished loans stay visible for 60 days after their term.
  social.founderLoans = social.founderLoans.filter((l) => l.status === 'active' || l.status === 'offered' || (l.startDay ?? l.expiresDay) + l.termDays + 60 > state.day);
}

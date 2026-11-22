/**
 * Month-end close for one company: billing and collections, hosting, payroll, loan instalments and
 * the KPI snapshot that rankings read.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { Tick } from '../../../../shared/models/index.ts';
import { balanceOf } from '../finance/ledger.ts';
import { incomeStatement } from '../finance/statements.ts';
import { segmentData } from './catalog.ts';
import { modifierBp } from './events.ts';
import { entry, line, tickOf } from './helpers.ts';
import { notifyCompany } from './notifications.ts';
import { cashOf, customersOf, mrrOf, productsOf } from './queries.ts';
import { CARD_FEE_BP, EMPLOYER_COSTS_BP, SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS } from './rules.ts';
import type { Company, SeasonState } from './state.ts';
import { DAYS_PER_MONTH, TICKS_PER_DAY } from './state.ts';

// ---------------------------------------------------------------- monthly processes
export function monthlyClose(state: SeasonState, company: Company): void {
  const id = company.id;
  const month = Math.floor(state.day / DAYS_PER_MONTH);
  const startOfPeriod = ((state.day - DAYS_PER_MONTH) * TICKS_PER_DAY) as Tick;

  // 1. Collect invoices that are due (bad debt written off), then bill the month just served.
  const due = company.pendingInvoices.filter((inv) => inv.dueDay <= state.day);
  company.pendingInvoices = company.pendingInvoices.filter((inv) => inv.dueDay > state.day);
  const badDebtExtra = modifierBp(state, 'bad_debt', null);
  for (const inv of due) {
    const lost = Math.round((inv.amountCents * Math.round((inv.badDebtBp * (10000 + badDebtExtra)) / 10000)) / 10000);
    const collected = inv.amountCents - lost;
    if (collected > 0)
      entry(state, 'AR_COLLECTION', 'Invoice collected', [line(id, ACCOUNTS.CASH.code, collected, 0), line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, 0, collected)]);
    if (lost > 0)
      entry(state, 'AR_WRITE_OFF', 'Unpaid invoice written off', [line(id, ACCOUNTS.BAD_DEBT.code, lost, 0), line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, 0, lost)]);
  }
  for (const p of productsOf(state, company)) {
    for (const s of SEGMENT_IDS) {
      const gross = p.customers[s] * p.priceCents;
      if (gross === 0) continue;
      const pay = segmentData(s).payment;
      const card = Math.round((gross * pay.cardShareBp) / 10000);
      const invoice = gross - card;
      // Cash shocks: while a collection delay (invoices) or a payout hold (cards) is active, money reaches the bank later.
      const delayDays = Math.max(0, Math.round(modifierBp(state, 'collection_delay', s) / 100));
      const holdDays = Math.max(0, Math.round(modifierBp(state, 'payout_hold', s) / 100));
      if (card > 0) {
        const fee = Math.round((card * CARD_FEE_BP) / 10000);
        if (holdDays === 0) {
          entry(state, 'SUBSCRIPTION_CARD_PAYMENT', `${p.name} card subscriptions (${s})`, [
            line(id, ACCOUNTS.CASH.code, card - fee, 0),
            line(id, ACCOUNTS.PAYMENT_PROCESSING_FEES.code, fee, 0),
            line(id, ACCOUNTS.SUBSCRIPTION_REVENUE.code, 0, card),
          ]);
        } else {
          entry(state, 'SUBSCRIPTION_INVOICE', `${p.name} card payouts on hold (${s})`, [
            line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, card - fee, 0),
            line(id, ACCOUNTS.PAYMENT_PROCESSING_FEES.code, fee, 0),
            line(id, ACCOUNTS.SUBSCRIPTION_REVENUE.code, 0, card),
          ]);
          company.pendingInvoices.push({ amountCents: card - fee, badDebtBp: 0, dueDay: state.day + holdDays });
        }
      }
      if (invoice > 0) {
        entry(state, 'SUBSCRIPTION_INVOICE', `${p.name} invoices (${s})`, [
          line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, invoice, 0),
          line(id, ACCOUNTS.SUBSCRIPTION_REVENUE.code, 0, invoice),
        ]);
        company.pendingInvoices.push({ amountCents: invoice, badDebtBp: pay.badDebtBp, dueDay: state.day + pay.invoiceTermDays + delayDays });
      }
    }
  }

  // 2. Hosting: pay last month's supplier bill (accounts payable), accrue this month's.
  const apBalance = balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_PAYABLE.code);
  if (apBalance > 0 && cashOf(state, id) >= apBalance)
    entry(state, 'AP_PAYMENT', 'Hosting bill paid', [line(id, ACCOUNTS.ACCOUNTS_PAYABLE.code, apBalance, 0), line(id, ACCOUNTS.CASH.code, 0, apBalance)]);
  let hosting = 0;
  for (const p of productsOf(state, company))
    for (const s of SEGMENT_IDS) hosting += p.customers[s] * segmentData(s).hostingCostPerCustomerMonthlyCents;
  hosting = Math.round((hosting * (10000 + modifierBp(state, 'hosting_cost', null))) / 10000);
  if (hosting > 0)
    entry(state, 'HOSTING_ACCRUAL', 'Hosting', [line(id, ACCOUNTS.HOSTING_INFRASTRUCTURE.code, hosting, 0), line(id, ACCOUNTS.ACCOUNTS_PAYABLE.code, 0, hosting)]);

  // 3. Payroll: accrue the month, then pay everything owed if cash allows.
  let payrollOnTime = true;
  if (company.employees.length > 0) {
    const salaries = company.employees.reduce((n, e) => n + e.salaryCents, 0);
    const employer = company.employees.reduce((n, e) => n + Math.round((e.salaryCents * EMPLOYER_COSTS_BP) / 10000), 0);
    entry(state, 'PAYROLL_ACCRUAL', 'Payroll', [
      line(id, ACCOUNTS.SALARIES.code, salaries, 0),
      line(id, ACCOUNTS.EMPLOYER_PAYROLL_COSTS.code, employer, 0),
      line(id, ACCOUNTS.ACCRUED_PAYROLL.code, 0, salaries + employer),
    ]);
    const tools = company.employees.length * SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS;
    if (cashOf(state, id) >= tools)
      entry(state, 'SOFTWARE_TOOLS', 'Software and tools', [line(id, ACCOUNTS.SOFTWARE_TOOLS.code, tools, 0), line(id, ACCOUNTS.CASH.code, 0, tools)]);
  }
  const owed = balanceOf(state.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code);
  if (owed > 0) {
    // Payments are capped at cash (ECONOMY_RULES 21): pay what the cash allows, the rest stays overdue and is retried daily.
    const paid = Math.min(owed, cashOf(state, id));
    if (paid > 0) entry(state, 'PAYROLL_PAYMENT', 'Payroll paid', [line(id, ACCOUNTS.ACCRUED_PAYROLL.code, paid, 0), line(id, ACCOUNTS.CASH.code, 0, paid)]);
    if (paid === owed) {
      company.payrollOverdueSinceDay = null;
    } else {
      payrollOnTime = false;
      company.payrollOverdueSinceDay ??= state.day;
      for (const e of company.employees) e.motivation = Math.max(0, e.motivation - 25);
      state.news.push({ day: state.day, text: `${company.name} could not pay its staff this month.` });
      notifyCompany(state, company, {
        kind: 'payroll_missed',
        severity: 'critical',
        title: 'Payroll missed',
        body: `${company.name} could not pay this month's salaries (€${Math.round(owed / 100).toLocaleString('en-GB')} owed). Motivation dropped; bankruptcy follows if payroll stays overdue.`,
      });
    }
  }

  // 4. Loan instalments: interest on the outstanding balance, then equal principal.
  let loanMissed = false;
  for (const loan of company.loans) {
    const interest = Math.round((loan.outstandingCents * loan.annualRateBp) / (10000 * 12));
    const principal = Math.min(loan.outstandingCents, Math.ceil(loan.principalCents / loan.termMonths));
    if (cashOf(state, id) < interest + principal) {
      payrollOnTime = false;
      loanMissed = true;
      company.payrollOverdueSinceDay ??= state.day; // a missed instalment starts the same 60-day clock
      state.news.push({ day: state.day, text: `${company.name} missed a loan instalment.` });
      notifyCompany(state, company, { kind: 'loan_missed', severity: 'critical', title: 'Loan instalment missed', body: `${company.name} could not pay a loan instalment of €${Math.round((interest + principal) / 100).toLocaleString('en-GB')}.` });
      continue;
    }
    if (interest > 0)
      entry(state, 'INTEREST_EXPENSE', 'Loan interest', [line(id, ACCOUNTS.INTEREST_EXPENSE.code, interest, 0), line(id, ACCOUNTS.CASH.code, 0, interest)]);
    entry(state, 'LOAN_REPAYMENT', 'Loan principal', [line(id, ACCOUNTS.LOANS_PAYABLE.code, principal, 0), line(id, ACCOUNTS.CASH.code, 0, principal)]);
    loan.outstandingCents -= principal;
    loan.monthsPaid += 1;
  }
  company.loans = company.loans.filter((l) => l.outstandingCents > 0);
  // Everything owed is settled: the overdue clock stops (a missed instalment alone must not outlive its cause).
  if (!loanMissed && balanceOf(state.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code) === 0) company.payrollOverdueSinceDay = null;

  // 5. Snapshot for KPIs and rankings.
  const is = incomeStatement(state.ledger, id, startOfPeriod, tickOf(state) - 1);
  let churned = 0;
  for (const p of productsOf(state, company)) {
    churned += p.lostThisMonth;
    p.gainedThisMonth = 0;
    p.lostThisMonth = 0;
  }
  company.history.push({
    month,
    mrrCents: mrrOf(state, company),
    revenueCents: is.revenueCents,
    operatingProfitCents: is.operatingProfitCents,
    cashCents: cashOf(state, id),
    customers: customersOf(state, company),
    churnedCustomers: churned,
    payrollPaidOnTime: payrollOnTime,
  });
}

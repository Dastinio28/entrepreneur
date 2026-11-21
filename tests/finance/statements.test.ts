import { describe, expect, it } from 'vitest';
import { ACCOUNTS } from '../../shared/constants/accounts.ts';
import type { TransactionType } from '../../shared/constants/transaction-types.ts';
import type { Cents, JournalLine, Tick } from '../../shared/models/index.ts';
import { createLedger, nextEntryId, postEntry, registerEntity, reverseEntry } from '../../server/src/simulation/finance/ledger.ts';
import type { Ledger } from '../../server/src/simulation/finance/ledger.ts';
import { balanceSheet, cashFlow, incomeStatement } from '../../server/src/simulation/finance/statements.ts';

const PERSON = 'person_1';
const CO = 'company_1';

function l(entityId: string, accountCode: number, debit: number, credit: number): JournalLine {
  return { entityId, accountCode, debitCents: debit as Cents, creditCents: credit as Cents };
}

function post(ledger: Ledger, type: TransactionType, tick: number, memo: string, lines: JournalLine[]): Ledger {
  return postEntry(ledger, {
    id: nextEntryId(ledger),
    seasonId: ledger.seasonId,
    tick: tick as Tick,
    type,
    memo,
    causeId: null,
    lines,
  });
}

const A = ACCOUNTS;

/**
 * Hand-computed scenario for company_1 (all amounts in cents):
 *
 *  t0  endowment 10,000.00 to the person; capital contribution 5,000.00 (financing)
 *  t1  incorporation fee 250.00 (opex, cash)
 *  t10 card sale 1,000.00 (revenue, cash)
 *  t11 invoice 100.00 (revenue, receivable: no cash)
 *  t12 grant 50.00 (other income, cash)
 *  t13 hosting 200.00 (cost of revenue, payable: no cash)
 *  t14 card fees 29.00 (cost of revenue, cash)
 *  t15 payroll 400.00 (opex, cash)
 *  t16 interest 50.00 (interest expense, cash)
 *  t17 income tax 30.00 (tax expense, payable: no cash)
 *  t18 loan drawdown 2,000.00 (financing)
 */
function scenario(): Ledger {
  let ledger = createLedger('season_s');
  ledger = registerEntity(ledger, PERSON, 'person');
  ledger = registerEntity(ledger, CO, 'company');
  ledger = post(ledger, 'SEASON_ENDOWMENT', 0, 'endowment', [l(PERSON, A.CASH.code, 1_000_000, 0), l(PERSON, A.OWNER_EQUITY.code, 0, 1_000_000)]);
  ledger = post(ledger, 'CAPITAL_CONTRIBUTION', 0, 'contribution', [
    l(PERSON, A.INVESTMENTS_IN_SHARES.code, 500_000, 0),
    l(PERSON, A.CASH.code, 0, 500_000),
    l(CO, A.CASH.code, 500_000, 0),
    l(CO, A.SHARE_CAPITAL.code, 0, 500_000),
  ]);
  ledger = post(ledger, 'INCORPORATION_FEE', 1, 'fee', [l(CO, A.OTHER_OPERATING_EXPENSES.code, 25_000, 0), l(CO, A.CASH.code, 0, 25_000)]);
  ledger = post(ledger, 'SUBSCRIPTION_CARD_PAYMENT', 10, 'sale', [l(CO, A.CASH.code, 100_000, 0), l(CO, A.SUBSCRIPTION_REVENUE.code, 0, 100_000)]);
  ledger = post(ledger, 'SUBSCRIPTION_INVOICE', 11, 'invoice', [l(CO, A.ACCOUNTS_RECEIVABLE.code, 10_000, 0), l(CO, A.SUBSCRIPTION_REVENUE.code, 0, 10_000)]);
  ledger = post(ledger, 'SUBSCRIPTION_CARD_PAYMENT', 12, 'grant', [l(CO, A.CASH.code, 5_000, 0), l(CO, A.OTHER_INCOME.code, 0, 5_000)]);
  ledger = post(ledger, 'HOSTING_ACCRUAL', 13, 'hosting', [l(CO, A.HOSTING_INFRASTRUCTURE.code, 20_000, 0), l(CO, A.ACCOUNTS_PAYABLE.code, 0, 20_000)]);
  ledger = post(ledger, 'SUBSCRIPTION_CARD_PAYMENT', 14, 'card fees', [l(CO, A.PAYMENT_PROCESSING_FEES.code, 2_900, 0), l(CO, A.CASH.code, 0, 2_900)]);
  ledger = post(ledger, 'PAYROLL_PAYMENT', 15, 'payroll', [l(CO, A.SALARIES.code, 40_000, 0), l(CO, A.CASH.code, 0, 40_000)]);
  ledger = post(ledger, 'INTEREST_EXPENSE', 16, 'interest', [l(CO, A.INTEREST_EXPENSE.code, 5_000, 0), l(CO, A.CASH.code, 0, 5_000)]);
  ledger = post(ledger, 'INCOME_TAX_ACCRUAL', 17, 'tax', [l(CO, A.INCOME_TAX_EXPENSE.code, 3_000, 0), l(CO, A.INCOME_TAX_PAYABLE.code, 0, 3_000)]);
  ledger = post(ledger, 'LOAN_DRAWDOWN', 18, 'loan', [l(CO, A.CASH.code, 200_000, 0), l(CO, A.LOANS_PAYABLE.code, 0, 200_000)]);
  return ledger;
}

describe('incomeStatement', () => {
  it('computes the full statement over the whole scenario', () => {
    const is = incomeStatement(scenario(), CO, 0, 18);
    expect(is).toMatchObject({
      revenueCents: 110_000,
      otherIncomeCents: 5_000,
      costOfRevenueCents: 22_900,
      grossProfitCents: 87_100,
      operatingExpensesCents: 65_000,
      operatingProfitCents: 22_100,
      interestExpenseCents: 5_000,
      incomeTaxCents: 3_000,
      netIncomeCents: 19_100,
    });
  });

  it('limits to an inclusive tick range', () => {
    const is = incomeStatement(scenario(), CO, 10, 13);
    expect(is).toMatchObject({
      revenueCents: 110_000,
      otherIncomeCents: 5_000,
      costOfRevenueCents: 20_000,
      grossProfitCents: 90_000,
      operatingExpensesCents: 0,
      operatingProfitCents: 90_000,
      interestExpenseCents: 0,
      incomeTaxCents: 0,
      netIncomeCents: 95_000,
    });
    expect(incomeStatement(scenario(), CO, 1, 1).netIncomeCents).toBe(-25_000);
    expect(incomeStatement(scenario(), CO, 100, 200).netIncomeCents).toBe(0);
  });

  it('reports zero for an entity without activity and for the person', () => {
    expect(incomeStatement(scenario(), PERSON, 0, 18).netIncomeCents).toBe(0);
  });
});

describe('balanceSheet', () => {
  it('balances with equity including cumulative net income', () => {
    const bs = balanceSheet(scenario(), CO, 18);
    expect(bs.assetsCents).toBe(742_100); // cash 732,100 + receivable 10,000
    expect(bs.liabilitiesCents).toBe(223_000); // payable 20,000 + tax 3,000 + loan 200,000
    expect(bs.contributedEquityCents).toBe(500_000);
    expect(bs.cumulativeNetIncomeCents).toBe(19_100);
    expect(bs.equityCents).toBe(519_100);
    expect(bs.isBalanced).toBe(true);
    expect(bs.lines.map((x) => [x.accountCode, x.balanceCents])).toEqual([
      [1000, 732_100],
      [1100, 10_000],
      [2000, 20_000],
      [2200, 3_000],
      [2500, 200_000],
      [3000, 500_000],
    ]);
  });

  it('is balanced at every point in time', () => {
    const ledger = scenario();
    for (let tick = 0; tick <= 20; tick++) {
      expect(balanceSheet(ledger, CO, tick).isBalanced).toBe(true);
      expect(balanceSheet(ledger, PERSON, tick).isBalanced).toBe(true);
    }
    const early = balanceSheet(ledger, CO, 1);
    expect(early.assetsCents).toBe(475_000);
    expect(early.equityCents).toBe(475_000);
  });

  it('shows the person as cash plus a share investment', () => {
    const bs = balanceSheet(scenario(), PERSON, 18);
    expect(bs.assetsCents).toBe(1_000_000);
    expect(bs.equityCents).toBe(1_000_000);
    expect(bs.lines.map((x) => [x.accountCode, x.balanceCents])).toEqual([
      [1000, 500_000],
      [1800, 500_000],
      [3900, 1_000_000],
    ]);
  });
});

describe('cashFlow', () => {
  it('groups cash lines by transaction category', () => {
    const cf = cashFlow(scenario(), CO, 0, 18);
    expect(cf).toMatchObject({
      operatingCents: 32_100, // -25,000 + 100,000 + 5,000 - 2,900 - 40,000 - 5,000
      investingCents: 0,
      financingCents: 700_000, // contribution 500,000 + loan 200,000
      netCents: 732_100,
    });
  });

  it('ignores entries without a cash line and respects the range', () => {
    const cf = cashFlow(scenario(), CO, 10, 15);
    expect(cf).toMatchObject({ operatingCents: 62_100, financingCents: 0, netCents: 62_100 });
    expect(cashFlow(scenario(), CO, 11, 11).netCents).toBe(0); // the invoice moves no cash
  });

  it('matches the Cash account balance change', () => {
    const ledger = scenario();
    expect(cashFlow(ledger, CO, 0, 18).netCents).toBe(balanceSheet(ledger, CO, 18).lines[0]?.balanceCents);
  });

  it('lets a REVERSAL inherit the category of the entry it reverses', () => {
    let ledger = scenario();
    // Entry numbers: 1 endowment, 2 contribution, 3 fee, 4 sale, ..., 12 loan.
    ledger = postEntry(ledger, reverseEntry(ledger, 'je_4', 20 as Tick)); // reverse the sale (operating)
    ledger = postEntry(ledger, reverseEntry(ledger, 'je_12', 21 as Tick)); // reverse the loan (financing)

    const sale = cashFlow(ledger, CO, 20, 20);
    expect(sale).toMatchObject({ operatingCents: -100_000, financingCents: 0, netCents: -100_000 });
    const loan = cashFlow(ledger, CO, 21, 21);
    expect(loan).toMatchObject({ operatingCents: 0, financingCents: -200_000, netCents: -200_000 });

    const all = cashFlow(ledger, CO, 0, 21);
    expect(all).toMatchObject({ operatingCents: -67_900, financingCents: 500_000, netCents: 432_100 });
    expect(incomeStatement(ledger, CO, 0, 21).revenueCents).toBe(10_000);
    expect(balanceSheet(ledger, CO, 21).isBalanced).toBe(true);
  });
});

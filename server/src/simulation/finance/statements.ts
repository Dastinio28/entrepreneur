/**
 * Financial statements computed from the ledger entries (never from cached balances), so any
 * period or point in time can be reported. Definitions follow docs brief section 8:
 *
 *   gross profit     = revenue (4000) - cost of revenue (5xxx)
 *   operating profit = gross profit - operating expenses (6xxx)
 *   net income       = operating profit + other income (4900) - interest (7000) - income tax (8000)
 *
 * Ranges are inclusive on both ends: an entry at tick T belongs to [from, to] when from <= T <= to.
 */
import { ACCOUNTS, findAccount } from '../../../../shared/constants/accounts.ts';
import type { StatementGroup } from '../../../../shared/constants/accounts.ts';
import { CASH_FLOW_CATEGORY } from '../../../../shared/constants/transaction-types.ts';
import type { CashFlowCategory } from '../../../../shared/constants/transaction-types.ts';
import type { EntityId, JournalEntry } from '../../../../shared/models/index.ts';
import { entriesOf, findEntry, signedBalance } from './ledger.ts';
import type { Ledger } from './ledger.ts';
import { cents, sub } from './money.ts';

export interface IncomeStatement {
  readonly entityId: EntityId;
  readonly fromTick: number;
  readonly toTick: number;
  readonly revenueCents: number;
  readonly otherIncomeCents: number;
  readonly costOfRevenueCents: number;
  readonly grossProfitCents: number;
  readonly operatingExpensesCents: number;
  readonly operatingProfitCents: number;
  readonly interestExpenseCents: number;
  readonly incomeTaxCents: number;
  readonly netIncomeCents: number;
}

/** Signed balances per account (normal-side positive) for one entity over a tick range. */
function accountTotals(
  ledger: Ledger,
  entityId: EntityId,
  fromTick: number,
  toTick: number,
): Map<number, { debit: number; credit: number }> {
  const totals = new Map<number, { debit: number; credit: number }>();
  for (const entry of entriesOf(ledger)) {
    if (entry.tick < fromTick) continue;
    if (entry.tick > toTick) break; // entries are posted in non-decreasing tick order
    for (const line of entry.lines) {
      if (line.entityId !== entityId) continue;
      const current = totals.get(line.accountCode) ?? { debit: 0, credit: 0 };
      current.debit = cents(current.debit + line.debitCents);
      current.credit = cents(current.credit + line.creditCents);
      totals.set(line.accountCode, current);
    }
  }
  return totals;
}

function groupTotal(totals: Map<number, { debit: number; credit: number }>, group: StatementGroup): number {
  let total = 0;
  for (const [code, { debit, credit }] of totals) {
    const account = findAccount(code);
    if (account === undefined || account.group !== group) continue;
    total = cents(total + signedBalance(account, debit, credit));
  }
  return total;
}

export function incomeStatement(
  ledger: Ledger,
  entityId: EntityId,
  fromTick: number,
  toTick: number,
): IncomeStatement {
  const totals = accountTotals(ledger, entityId, fromTick, toTick);
  const revenueCents = groupTotal(totals, 'revenue');
  const otherIncomeCents = groupTotal(totals, 'other_income');
  const costOfRevenueCents = groupTotal(totals, 'cost_of_revenue');
  const operatingExpensesCents = groupTotal(totals, 'operating_expenses');
  const interestExpenseCents = groupTotal(totals, 'interest_expense');
  const incomeTaxCents = groupTotal(totals, 'income_tax');

  const grossProfitCents = sub(revenueCents, costOfRevenueCents);
  const operatingProfitCents = sub(grossProfitCents, operatingExpensesCents);
  const netIncomeCents = sub(sub(cents(operatingProfitCents + otherIncomeCents), interestExpenseCents), incomeTaxCents);

  return {
    entityId,
    fromTick,
    toTick,
    revenueCents,
    otherIncomeCents,
    costOfRevenueCents,
    grossProfitCents,
    operatingExpensesCents,
    operatingProfitCents,
    interestExpenseCents,
    incomeTaxCents,
    netIncomeCents,
  };
}

export interface BalanceSheetLine {
  readonly accountCode: number;
  readonly accountName: string;
  readonly group: 'assets' | 'liabilities' | 'equity';
  readonly balanceCents: number;
}

export interface BalanceSheet {
  readonly entityId: EntityId;
  readonly atTick: number;
  readonly assetsCents: number;
  readonly liabilitiesCents: number;
  /** Contributed equity (accounts 3xxx) plus cumulative net income. */
  readonly equityCents: number;
  readonly contributedEquityCents: number;
  readonly cumulativeNetIncomeCents: number;
  readonly lines: readonly BalanceSheetLine[];
  /** assets = liabilities + equity, where equity includes cumulative net income. */
  readonly isBalanced: boolean;
}

export function balanceSheet(ledger: Ledger, entityId: EntityId, atTick: number): BalanceSheet {
  const totals = accountTotals(ledger, entityId, 0, atTick);
  const lines: BalanceSheetLine[] = [];
  for (const [code, { debit, credit }] of [...totals].sort((a, b) => a[0] - b[0])) {
    const account = findAccount(code);
    if (account === undefined) continue;
    if (account.group !== 'assets' && account.group !== 'liabilities' && account.group !== 'equity') continue;
    const balanceCents = signedBalance(account, debit, credit);
    if (balanceCents === 0) continue;
    lines.push({ accountCode: code, accountName: account.name, group: account.group, balanceCents });
  }

  const assetsCents = groupSum(lines, 'assets');
  const liabilitiesCents = groupSum(lines, 'liabilities');
  const contributedEquityCents = groupSum(lines, 'equity');
  const cumulativeNetIncomeCents = incomeStatement(ledger, entityId, 0, atTick).netIncomeCents;
  const equityCents = cents(contributedEquityCents + cumulativeNetIncomeCents);

  return {
    entityId,
    atTick,
    assetsCents,
    liabilitiesCents,
    equityCents,
    contributedEquityCents,
    cumulativeNetIncomeCents,
    lines,
    isBalanced: assetsCents === liabilitiesCents + equityCents,
  };
}

function groupSum(lines: readonly BalanceSheetLine[], group: BalanceSheetLine['group']): number {
  let total = 0;
  for (const line of lines) if (line.group === group) total = cents(total + line.balanceCents);
  return total;
}

export interface CashFlowStatement {
  readonly entityId: EntityId;
  readonly fromTick: number;
  readonly toTick: number;
  readonly operatingCents: number;
  readonly investingCents: number;
  readonly financingCents: number;
  readonly netCents: number;
}

/** Cash-flow category of an entry; a REVERSAL inherits the category of the entry it reverses. */
export function cashFlowCategoryOf(ledger: Ledger, entry: JournalEntry): CashFlowCategory {
  if (entry.type !== 'REVERSAL') return CASH_FLOW_CATEGORY[entry.type];
  const target = entry.causeId === null ? undefined : findEntry(ledger, entry.causeId);
  if (target === undefined || target.type === 'REVERSAL') {
    throw new Error(`Reversal ${entry.id} does not reference a reversible entry`);
  }
  return CASH_FLOW_CATEGORY[target.type];
}

/** Direct-method cash flow from the Cash (1000) lines of an entity over a tick range. */
export function cashFlow(ledger: Ledger, entityId: EntityId, fromTick: number, toTick: number): CashFlowStatement {
  const flows: Record<CashFlowCategory, number> = { operating: 0, investing: 0, financing: 0 };
  for (const entry of entriesOf(ledger)) {
    if (entry.tick < fromTick) continue;
    if (entry.tick > toTick) break;
    let net = 0;
    for (const line of entry.lines) {
      if (line.entityId === entityId && line.accountCode === ACCOUNTS.CASH.code) {
        net = cents(net + line.debitCents - line.creditCents);
      }
    }
    if (net === 0) continue;
    const category = cashFlowCategoryOf(ledger, entry);
    flows[category] = cents(flows[category] + net);
  }
  return {
    entityId,
    fromTick,
    toTick,
    operatingCents: flows.operating,
    investingCents: flows.investing,
    financingCents: flows.financing,
    netCents: cents(flows.operating + flows.investing + flows.financing),
  };
}

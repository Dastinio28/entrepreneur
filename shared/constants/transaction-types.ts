/**
 * Journal entry types, ruleset v1.
 *
 * Types are stable identifiers: add new ones at the end, never rename or remove one.
 * The cash-flow category drives the direct-method cash flow statement.
 * See docs/ECONOMY_RULES.md, section "Transaction types".
 */

export const TRANSACTION_TYPES = [
  'SEASON_ENDOWMENT',
  'CAPITAL_CONTRIBUTION',
  'INCORPORATION_FEE',
  'SUBSCRIPTION_CARD_PAYMENT',
  'SUBSCRIPTION_INVOICE',
  'AR_COLLECTION',
  'AR_WRITE_OFF',
  'PAYROLL_ACCRUAL',
  'PAYROLL_PAYMENT',
  'MARKETING_SPEND',
  'HOSTING_ACCRUAL',
  'AP_PAYMENT',
  'SOFTWARE_TOOLS',
  'RECRUITMENT_FEE',
  'SEVERANCE',
  'OUTSOURCED_DEVELOPMENT',
  'EQUITY_ROUND',
  'LOAN_DRAWDOWN',
  'LOAN_REPAYMENT',
  'INTEREST_EXPENSE',
  'INCOME_TAX_ACCRUAL',
  'INCOME_TAX_PAYMENT',
  'REVERSAL',
  // Round 4: the social economy (ECONOMY_RULES 33).
  'PARTNERSHIP_SPEND',
  'FOUNDER_LOAN_DRAWDOWN',
  'FOUNDER_LOAN_REPAYMENT',
  'FOUNDER_LOAN_INTEREST',
  'FOUNDER_LOAN_WRITE_OFF',
  'HOSTILE_ACTION_SPEND',
  'RETENTION_BONUS',
] as const;

export type TransactionType = (typeof TRANSACTION_TYPES)[number];

export const CASH_FLOW_CATEGORIES = ['operating', 'investing', 'financing'] as const;
export type CashFlowCategory = (typeof CASH_FLOW_CATEGORIES)[number];

/**
 * Cash-flow statement category of the cash lines of each entry type.
 * REVERSAL entries inherit the category of the entry they reverse.
 */
export const CASH_FLOW_CATEGORY: Readonly<Record<Exclude<TransactionType, 'REVERSAL'>, CashFlowCategory>> = {
  SEASON_ENDOWMENT: 'financing',
  CAPITAL_CONTRIBUTION: 'financing',
  INCORPORATION_FEE: 'operating',
  SUBSCRIPTION_CARD_PAYMENT: 'operating',
  SUBSCRIPTION_INVOICE: 'operating',
  AR_COLLECTION: 'operating',
  AR_WRITE_OFF: 'operating',
  PAYROLL_ACCRUAL: 'operating',
  PAYROLL_PAYMENT: 'operating',
  MARKETING_SPEND: 'operating',
  HOSTING_ACCRUAL: 'operating',
  AP_PAYMENT: 'operating',
  SOFTWARE_TOOLS: 'operating',
  RECRUITMENT_FEE: 'operating',
  SEVERANCE: 'operating',
  OUTSOURCED_DEVELOPMENT: 'operating',
  EQUITY_ROUND: 'financing',
  LOAN_DRAWDOWN: 'financing',
  LOAN_REPAYMENT: 'financing',
  INTEREST_EXPENSE: 'operating',
  INCOME_TAX_ACCRUAL: 'operating',
  INCOME_TAX_PAYMENT: 'operating',
  PARTNERSHIP_SPEND: 'operating',
  FOUNDER_LOAN_DRAWDOWN: 'financing',
  FOUNDER_LOAN_REPAYMENT: 'financing',
  FOUNDER_LOAN_INTEREST: 'operating',
  FOUNDER_LOAN_WRITE_OFF: 'operating',
  HOSTILE_ACTION_SPEND: 'operating',
  RETENTION_BONUS: 'operating',
};

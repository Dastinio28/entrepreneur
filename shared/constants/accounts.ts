/**
 * Chart of accounts, ruleset v1.
 *
 * Account codes are stable identifiers: never renumber, rename the key, or reuse a code.
 * Every journal line names an entity (person or company) and one of these accounts.
 * See docs/ECONOMY_RULES.md, section "Ledger".
 */

export const ENTITY_KINDS = ['person', 'company'] as const;
export type EntityKind = (typeof ENTITY_KINDS)[number];

export const ACCOUNT_TYPES = ['asset', 'liability', 'equity', 'revenue', 'expense'] as const;
export type AccountType = (typeof ACCOUNT_TYPES)[number];

/** Line of the financial statements an account rolls up into. */
export const STATEMENT_GROUPS = [
  'assets',
  'liabilities',
  'equity',
  'revenue',
  'other_income',
  'cost_of_revenue',
  'operating_expenses',
  'interest_expense',
  'income_tax',
] as const;
export type StatementGroup = (typeof STATEMENT_GROUPS)[number];

export type NormalBalance = 'debit' | 'credit';

export interface AccountDefinition {
  readonly code: number;
  readonly name: string;
  readonly type: AccountType;
  readonly normalBalance: NormalBalance;
  readonly group: StatementGroup;
  /** Entity kinds allowed to post to this account. */
  readonly entityKinds: readonly EntityKind[];
}

export const ACCOUNTS = {
  // Assets
  CASH: { code: 1000, name: 'Cash', type: 'asset', normalBalance: 'debit', group: 'assets', entityKinds: ['person', 'company'] },
  ACCOUNTS_RECEIVABLE: { code: 1100, name: 'Accounts receivable', type: 'asset', normalBalance: 'debit', group: 'assets', entityKinds: ['company'] },
  /** Founder loans granted to another founder's company (ECONOMY_RULES 33.4). */
  LOANS_RECEIVABLE: { code: 1300, name: 'Loans receivable', type: 'asset', normalBalance: 'debit', group: 'assets', entityKinds: ['person', 'company'] },
  INVESTMENTS_IN_SHARES: { code: 1800, name: 'Investments in shares', type: 'asset', normalBalance: 'debit', group: 'assets', entityKinds: ['person'] },
  // Liabilities
  ACCOUNTS_PAYABLE: { code: 2000, name: 'Accounts payable', type: 'liability', normalBalance: 'credit', group: 'liabilities', entityKinds: ['company'] },
  ACCRUED_PAYROLL: { code: 2100, name: 'Accrued payroll', type: 'liability', normalBalance: 'credit', group: 'liabilities', entityKinds: ['company'] },
  INCOME_TAX_PAYABLE: { code: 2200, name: 'Income tax payable', type: 'liability', normalBalance: 'credit', group: 'liabilities', entityKinds: ['company'] },
  LOANS_PAYABLE: { code: 2500, name: 'Loans payable', type: 'liability', normalBalance: 'credit', group: 'liabilities', entityKinds: ['company'] },
  // Equity
  SHARE_CAPITAL: { code: 3000, name: 'Share capital', type: 'equity', normalBalance: 'credit', group: 'equity', entityKinds: ['company'] },
  SHARE_PREMIUM: { code: 3100, name: 'Share premium', type: 'equity', normalBalance: 'credit', group: 'equity', entityKinds: ['company'] },
  RETAINED_EARNINGS: { code: 3200, name: 'Retained earnings', type: 'equity', normalBalance: 'credit', group: 'equity', entityKinds: ['company'] },
  OWNER_EQUITY: { code: 3900, name: 'Owner equity', type: 'equity', normalBalance: 'credit', group: 'equity', entityKinds: ['person'] },
  // Revenue and other income
  SUBSCRIPTION_REVENUE: { code: 4000, name: 'Subscription revenue', type: 'revenue', normalBalance: 'credit', group: 'revenue', entityKinds: ['company'] },
  OTHER_INCOME: { code: 4900, name: 'Other income', type: 'revenue', normalBalance: 'credit', group: 'other_income', entityKinds: ['company'] },
  // Cost of revenue
  HOSTING_INFRASTRUCTURE: { code: 5000, name: 'Hosting and infrastructure', type: 'expense', normalBalance: 'debit', group: 'cost_of_revenue', entityKinds: ['company'] },
  PAYMENT_PROCESSING_FEES: { code: 5100, name: 'Payment processing fees', type: 'expense', normalBalance: 'debit', group: 'cost_of_revenue', entityKinds: ['company'] },
  // Operating expenses
  SALARIES: { code: 6000, name: 'Salaries', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  EMPLOYER_PAYROLL_COSTS: { code: 6100, name: 'Employer payroll costs', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  MARKETING: { code: 6200, name: 'Marketing', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  RECRUITMENT: { code: 6300, name: 'Recruitment', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  OFFICE_RENT: { code: 6400, name: 'Office and rent', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  SOFTWARE_TOOLS: { code: 6500, name: 'Software and tools', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  OUTSOURCED_DEVELOPMENT: { code: 6600, name: 'Outsourced development', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  BAD_DEBT: { code: 6700, name: 'Bad debt', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  SEVERANCE: { code: 6800, name: 'Severance', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  OTHER_OPERATING_EXPENSES: { code: 6900, name: 'Other operating expenses', type: 'expense', normalBalance: 'debit', group: 'operating_expenses', entityKinds: ['company'] },
  // Financing and tax
  INTEREST_EXPENSE: { code: 7000, name: 'Interest expense', type: 'expense', normalBalance: 'debit', group: 'interest_expense', entityKinds: ['company'] },
  INCOME_TAX_EXPENSE: { code: 8000, name: 'Income tax expense', type: 'expense', normalBalance: 'debit', group: 'income_tax', entityKinds: ['company'] },
} as const satisfies Record<string, AccountDefinition>;

export type AccountKey = keyof typeof ACCOUNTS;
export type AccountCode = (typeof ACCOUNTS)[AccountKey]['code'];

/** Every account definition, ordered by code. */
export const ACCOUNT_LIST: readonly AccountDefinition[] = Object.values(ACCOUNTS)
  .slice()
  .sort((a, b) => a.code - b.code);

const BY_CODE: ReadonlyMap<number, AccountDefinition> = new Map(ACCOUNT_LIST.map((a) => [a.code, a]));

/** Returns the account definition for a code, or undefined when the code is unknown. */
export function findAccount(code: number): AccountDefinition | undefined {
  return BY_CODE.get(code);
}

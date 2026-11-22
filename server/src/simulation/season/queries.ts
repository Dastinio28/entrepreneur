/**
 * Read-only questions about the season: cash, products, MRR, burn, productivity. No mutation.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { balanceOf } from '../finance/ledger.ts';
import { segmentData } from './catalog.ts';
import { outsourcedDaily } from './outsourcing.ts';
import { EMPLOYER_COSTS_BP, SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS } from './rules.ts';
import { roundDiv } from './helpers.ts';
import type { Company, Employee, Product, SeasonState } from './state.ts';
import { DAYS_PER_MONTH } from './state.ts';

export function cashOf(state: SeasonState, entityId: string): number {
  return balanceOf(state.ledger, entityId, ACCOUNTS.CASH.code);
}

export function companyById(state: SeasonState, id: string): Company | undefined {
  return state.companies.find((c) => c.id === id);
}

export function productsOf(state: SeasonState, company: Company): Product[] {
  return state.products.filter((p) => p.companyId === company.id && p.status !== 'retired');
}

export function mrrOf(state: SeasonState, company: Company): number {
  let total = 0;
  for (const p of productsOf(state, company)) for (const s of SEGMENT_IDS) total += p.customers[s] * p.priceCents;
  return total;
}

export function customersOf(state: SeasonState, company: Company): number {
  let total = 0;
  for (const p of productsOf(state, company)) for (const s of SEGMENT_IDS) total += p.customers[s];
  return total;
}

/** Monthly payroll cost (salary + employer costs) of the current team. */
export function monthlyPayrollOf(company: Company): number {
  return company.employees.reduce((n, e) => n + e.salaryCents + roundDiv(e.salaryCents * EMPLOYER_COSTS_BP, 10000), 0);
}

/** Recurring monthly outflow estimate used for runway: payroll, tools, marketing, hosting. */
export function monthlyBurnOf(state: SeasonState, company: Company): number {
  const marketing = productsOf(state, company).reduce((n, p) => n + p.marketingDailyCents * DAYS_PER_MONTH, 0);
  let hosting = 0;
  for (const p of productsOf(state, company))
    for (const s of SEGMENT_IDS) hosting += p.customers[s] * segmentData(s).hostingCostPerCustomerMonthlyCents;
  return monthlyPayrollOf(company) + company.employees.length * SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS + marketing + hosting + outsourcedDaily(company.outsourcedMonthlyCents ?? 0).cents * DAYS_PER_MONTH;
}

/** Productivity in bp (ECONOMY_RULES 16.2): skill × experience × motivation. */
export function productivityBp(e: Employee): number {
  const skillBp = 6000 + 80 * e.skill;
  const expBp = 9000 + 150 * Math.min(e.experienceYears, 10);
  const motBp = 5000 + 50 * e.motivation;
  return Math.floor((((skillBp * expBp) / 10000) * motBp) / 10000);
}

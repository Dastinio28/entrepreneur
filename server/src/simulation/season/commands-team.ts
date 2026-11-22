/**
 * Team commands: outsourced development budget, salaries, hiring and firing.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { catalog } from './catalog.ts';
import { fail } from './command-types.ts';
import type { Command, CommandResult } from './command-types.ts';
import { entry, line } from './helpers.ts';
import { salaryBand } from './people.ts';
import { cashOf } from './queries.ts';
import { SALARY_CUT_MOTIVATION_HIT } from './rules.ts';
import type { Company, SeasonState } from './state.ts';

type Of<T extends Command['type']> = Extract<Command, { type: T }>;

export function setOutsourcedBudget(company: Company, cmd: Of<'SET_OUTSOURCED_DEV_BUDGET'>): CommandResult {
  const max = catalog().product.outsourcedDevelopment.maxMonthlyBudgetCents;
  if (cmd.monthlyBudgetCents < 0 || cmd.monthlyBudgetCents > max) return fail('BUDGET_RANGE', `Outsourcing budget must be between €0 and €${max / 100} per month`);
  company.outsourcedMonthlyCents = cmd.monthlyBudgetCents;
  return { ok: true };
}

export function setEmployeeSalary(company: Company, cmd: Of<'SET_EMPLOYEE_SALARY'>): CommandResult {
  const e = company.employees.find((x) => x.id === cmd.employeeId);
  if (e === undefined) return fail('UNKNOWN_EMPLOYEE', 'Not your employee');
  const band = salaryBand(e.role);
  if (cmd.salaryCents < band.min || cmd.salaryCents > band.max) return fail('SALARY_RANGE', `Salary must be between €${band.min / 100} and €${band.max / 100} per month`);
  if (cmd.salaryCents < e.salaryCents) e.motivation = Math.max(0, e.motivation - SALARY_CUT_MOTIVATION_HIT);
  e.salaryCents = cmd.salaryCents;
  return { ok: true };
}

export function fireEmployee(state: SeasonState, company: Company, cmd: Of<'FIRE_EMPLOYEE'>): CommandResult {
  const e = company.employees.find((x) => x.id === cmd.employeeId);
  if (e === undefined) return fail('UNKNOWN_EMPLOYEE', 'Not your employee');
  const severance = e.salaryCents;
  if (cashOf(state, company.id) < severance) return fail('INSUFFICIENT_FUNDS', 'Cannot pay severance');
  entry(state, 'SEVERANCE', `Severance ${e.name}`, [
    line(company.id, ACCOUNTS.SEVERANCE.code, severance, 0),
    line(company.id, ACCOUNTS.CASH.code, 0, severance),
  ]);
  company.employees = company.employees.filter((x) => x.id !== e.id);
  return { ok: true };
}

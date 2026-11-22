/**
 * People: the shared candidate market, salary bands and the motivation drift of employees.
 */
import { ROLE_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { RoleId } from '../../../../shared/constants/catalog-ids.ts';
import type { Rng } from '../random/prng.ts';
import { catalog, roleData } from './catalog.ts';
import { modifierBp } from './events.ts';
import { newId } from './helpers.ts';
import { CANDIDATES_PER_ROLE } from './rules.ts';
import type { Company, Employee, SeasonState } from './state.ts';

// ---------------------------------------------------------------- candidate market (shared)
function nameFor(rng: Rng): string {
  const names = catalog().employeeNames;
  return `${rng.pick(names.firstNames)} ${rng.pick(names.lastNames)}`;
}

export function refreshCandidates(state: SeasonState, rng: Rng): void {
  state.candidates = state.candidates.filter((c) => c.availableUntilDay > state.day);
  const salaryBp = 10000 + modifierBp(state, 'salary_market', null);
  for (const role of ROLE_IDS) {
    const r = roleData(role);
    let count = state.candidates.filter((c) => c.role === role).length;
    while (count < CANDIDATES_PER_ROLE) {
      const skill = Math.round((rng.nextInt(10, 95) + rng.nextInt(10, 95) + rng.nextInt(10, 95) + rng.nextInt(10, 95)) / 4);
      const experienceYears = Math.max(0, Math.min(20, Math.round((skill - 30) / 8) + rng.nextInt(-2, 2)));
      const base = r.salaryMonthlyMinCents + Math.floor(((r.salaryMonthlyMaxCents - r.salaryMonthlyMinCents) * (skill - 10)) / 85);
      const asking = Math.round((base * salaryBp) / 10000 / 1000) * 1000;
      state.candidates.push({
        id: newId(state, 'cand'),
        name: nameFor(rng),
        role,
        skill,
        experienceYears,
        askingSalaryCents: asking,
        availableUntilDay: state.day + rng.nextInt(14, 45),
      });
      count++;
    }
  }
}

// ---------------------------------------------------------------- daily processes
export function teamCount(company: Company, role: RoleId): number {
  return company.employees.filter((e) => e.role === role).length;
}


/** Allowed monthly salary for a role: 80% of the market minimum to 150% of the market maximum. */
export function salaryBand(role: RoleId): { min: number; max: number; reference: number } {
  const r = catalog().roles.find((x) => x.id === role)!;
  return { min: Math.floor((r.salaryMonthlyMinCents * 8) / 10), max: Math.floor((r.salaryMonthlyMaxCents * 3) / 2), reference: Math.floor((r.salaryMonthlyMinCents + r.salaryMonthlyMaxCents) / 2) };
}

/** Motivation target: 70 at the market reference salary, ±4 points per 10% above or below, clamped 30–95. */
export function motivationTarget(e: Employee): number {
  const payBp = Math.floor((e.salaryCents * 10000) / salaryBand(e.role).reference);
  return Math.max(30, Math.min(95, 70 + Math.trunc((payBp - 10000) / 250)));
}

export function motivationDrift(company: Company): void {
  for (const e of company.employees) {
    if (company.payrollOverdueSinceDay !== null) continue;
    const target = motivationTarget(e);
    if (e.motivation < target) e.motivation += 1;
    else if (e.motivation > target) e.motivation -= 1;
  }
}

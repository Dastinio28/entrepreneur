import type { RoleId } from '../constants/catalog-ids.ts';
import type { CandidateId, Cents, CompanyId, EmployeeId, Tick } from './primitives.ts';

export interface Employee {
  readonly id: EmployeeId;
  readonly companyId: CompanyId;
  readonly roleId: RoleId;
  readonly name: string;
  readonly salaryMonthlyCents: Cents;
  readonly experienceYears: number;
  /** 0 to 100. */
  readonly skill: number;
  /** 0 to 100. */
  readonly motivation: number;
  readonly hiredTick: Tick;
}

export interface Candidate {
  readonly id: CandidateId;
  readonly roleId: RoleId;
  readonly name: string;
  /** 0 to 100. */
  readonly skill: number;
  readonly experienceYears: number;
  readonly askingSalaryMonthlyCents: Cents;
  readonly availableUntilTick: Tick;
}

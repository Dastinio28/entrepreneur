/**
 * Command catalog and the result type shared by every command handler.
 */
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';

export type Command =
  | { type: 'CREATE_COMPANY'; name: string; contributionCents: number }
  | { type: 'TOP_UP_CAPITAL'; amountCents: number }
  | { type: 'CREATE_PRODUCT'; name: string; segments: SegmentId[]; priceCents: number }
  | { type: 'SET_PRODUCT_PRICE'; productId: string; priceCents: number }
  | { type: 'LAUNCH_PRODUCT'; productId: string }
  | { type: 'SET_MARKETING_BUDGET'; productId: string; dailyBudgetCents: number }
  | { type: 'HIRE_CANDIDATE'; candidateId: string }
  | { type: 'MAKE_HIRE_OFFER'; candidateId: string; salaryCents: number }
  | { type: 'WITHDRAW_HIRE_OFFER'; offerId: string }
  | { type: 'FIRE_EMPLOYEE'; employeeId: string }
  | { type: 'REQUEST_FINANCING'; archetypeId: string; amountCents: number }
  | { type: 'ACCEPT_OFFER'; offerId: string }
  | { type: 'DECLINE_OFFER'; offerId: string }
  | { type: 'REQUEST_LOAN'; amountCents: number }
  | { type: 'SET_OUTSOURCED_DEV_BUDGET'; monthlyBudgetCents: number }
  | { type: 'SET_EMPLOYEE_SALARY'; employeeId: string; salaryCents: number };

/** `id` is the id of the product, employee, offer or loan the command created or affected; `message` is human wording. */
export type CommandResult = { ok: true; id?: string; message?: string } | { ok: false; code: string; message: string };

export function fail(code: string, message: string): CommandResult {
  return { ok: false, code, message };
}

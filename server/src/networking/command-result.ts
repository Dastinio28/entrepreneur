/**
 * The command result every client receives, over WebSocket (`command_result`) and HTTP (`/command`):
 * `{ ok, commandId, type, targetId?, message, error?: {code, message} }`, plus the older fields
 * (`status`, `code`, `id`, `sequence`, `appliedAfterTick`) that existing clients read.
 */
import type { CommandResult } from '../simulation/season/engine.ts';

const SUCCESS_MESSAGES: Readonly<Record<string, string>> = {
  CREATE_COMPANY: 'Company founded.',
  TOP_UP_CAPITAL: 'Capital added to the company.',
  CREATE_PRODUCT: 'Product created.',
  SET_PRODUCT_PRICE: 'Price updated.',
  LAUNCH_PRODUCT: 'Product launched.',
  SET_MARKETING_BUDGET: 'Marketing budget updated.',
  SET_OUTSOURCED_DEV_BUDGET: 'Outsourced development budget updated.',
  HIRE_CANDIDATE: 'Offer sent.',
  MAKE_HIRE_OFFER: 'Offer sent.',
  WITHDRAW_HIRE_OFFER: 'Offer withdrawn.',
  FIRE_EMPLOYEE: 'Employee dismissed.',
  SET_EMPLOYEE_SALARY: 'Salary updated.',
  REQUEST_FINANCING: 'Financing requested.',
  REQUEST_LOAN: 'Loan granted.',
  ACCEPT_OFFER: 'Offer accepted. The funds are in your account.',
  DECLINE_OFFER: 'Offer declined.',
};

/** Gives a successful result its human message (the handler's own wording wins). */
export function withMessage(type: string, result: CommandResult): CommandResult {
  if (!result.ok || (result.message !== undefined && result.message !== '')) return result;
  return { ...result, message: SUCCESS_MESSAGES[type] ?? 'Done.' };
}

export interface WireOutcome {
  readonly commandId: string;
  readonly type: string;
  readonly status: 'accepted' | 'rejected' | 'duplicate';
  readonly result: CommandResult;
  readonly sequence: number;
  readonly appliedAfterTick: number;
}

export function wireResult(o: WireOutcome): Record<string, unknown> {
  const r = o.result;
  const base = { commandId: o.commandId, type: o.type, status: o.status, appliedAfterTick: o.appliedAfterTick, sequence: o.sequence };
  if (r.ok) {
    const message = r.message !== undefined && r.message !== '' ? r.message : (SUCCESS_MESSAGES[o.type] ?? 'Done.');
    return { ok: true, ...base, ...(r.id === undefined ? {} : { targetId: r.id, id: r.id }), code: 'OK', message };
  }
  return { ok: false, ...base, code: r.code, message: r.message, error: { code: r.code, message: r.message } };
}

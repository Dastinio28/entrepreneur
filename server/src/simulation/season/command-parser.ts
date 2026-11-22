/**
 * Validation of untrusted command input (network or AI) into a typed Command.
 */
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { fail } from './command-types.ts';
import type { Command, CommandResult } from './command-types.ts';
import { parseWorldCommand } from './command-parser-world.ts';

const isInt = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v);
const isName = (v: unknown): v is string => typeof v === 'string' && v.trim().length >= 2 && v.length <= 40;

/** Validates untrusted input (from the network or an AI) into a Command, or returns an error. */
export function parseCommand(raw: unknown): Command | CommandResult {
  if (typeof raw !== 'object' || raw === null) return fail('INVALID', 'Command must be an object');
  const c = raw as Record<string, unknown>;
  switch (c.type) {
    case 'CREATE_COMPANY':
      if (!isName(c.name) || !isInt(c.contributionCents)) return fail('INVALID', 'name and contributionCents required');
      return { type: 'CREATE_COMPANY', name: c.name.trim(), contributionCents: c.contributionCents };
    case 'TOP_UP_CAPITAL':
      if (!isInt(c.amountCents)) return fail('INVALID', 'amountCents required');
      return { type: 'TOP_UP_CAPITAL', amountCents: c.amountCents };
    case 'CREATE_PRODUCT': {
      const segs = c.segments;
      if (!isName(c.name) || !isInt(c.priceCents) || !Array.isArray(segs) || segs.length === 0) return fail('INVALID', 'name, segments, priceCents required');
      if (!segs.every((s) => (SEGMENT_IDS as readonly unknown[]).includes(s)) || new Set(segs).size !== segs.length) return fail('INVALID', 'Unknown or duplicate segment');
      return { type: 'CREATE_PRODUCT', name: c.name.trim(), segments: segs as SegmentId[], priceCents: c.priceCents };
    }
    case 'SET_PRODUCT_PRICE':
      if (typeof c.productId !== 'string' || !isInt(c.priceCents)) return fail('INVALID', 'productId and priceCents required');
      return { type: 'SET_PRODUCT_PRICE', productId: c.productId, priceCents: c.priceCents };
    case 'LAUNCH_PRODUCT':
      if (typeof c.productId !== 'string') return fail('INVALID', 'productId required');
      return { type: 'LAUNCH_PRODUCT', productId: c.productId };
    case 'SET_MARKETING_BUDGET':
      if (typeof c.productId !== 'string' || !isInt(c.dailyBudgetCents)) return fail('INVALID', 'productId and dailyBudgetCents required');
      return { type: 'SET_MARKETING_BUDGET', productId: c.productId, dailyBudgetCents: c.dailyBudgetCents };
    case 'HIRE_CANDIDATE':
      if (typeof c.candidateId !== 'string') return fail('INVALID', 'candidateId required');
      return { type: 'HIRE_CANDIDATE', candidateId: c.candidateId };
    case 'MAKE_HIRE_OFFER':
      if (typeof c.candidateId !== 'string' || !isInt(c.salaryCents)) return fail('INVALID', 'candidateId and salaryCents required');
      return { type: 'MAKE_HIRE_OFFER', candidateId: c.candidateId, salaryCents: c.salaryCents };
    case 'WITHDRAW_HIRE_OFFER':
      if (typeof c.offerId !== 'string') return fail('INVALID', 'offerId required');
      return { type: 'WITHDRAW_HIRE_OFFER', offerId: c.offerId };
    case 'FIRE_EMPLOYEE':
      if (typeof c.employeeId !== 'string') return fail('INVALID', 'employeeId required');
      return { type: 'FIRE_EMPLOYEE', employeeId: c.employeeId };
    case 'REQUEST_FINANCING':
      if (typeof c.archetypeId !== 'string' || !isInt(c.amountCents)) return fail('INVALID', 'archetypeId and amountCents required');
      return { type: 'REQUEST_FINANCING', archetypeId: c.archetypeId, amountCents: c.amountCents };
    case 'REQUEST_LOAN':
      if (!isInt(c.amountCents)) return fail('INVALID', 'amountCents required');
      return { type: 'REQUEST_LOAN', amountCents: c.amountCents };
    case 'SET_OUTSOURCED_DEV_BUDGET':
      if (!isInt(c.monthlyBudgetCents)) return fail('INVALID', 'monthlyBudgetCents required');
      return { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: c.monthlyBudgetCents };
    case 'SET_EMPLOYEE_SALARY':
      if (typeof c.employeeId !== 'string' || !isInt(c.salaryCents)) return fail('INVALID', 'employeeId and salaryCents required');
      return { type: 'SET_EMPLOYEE_SALARY', employeeId: c.employeeId, salaryCents: c.salaryCents };
    case 'ACCEPT_OFFER':
    case 'DECLINE_OFFER':
      if (typeof c.offerId !== 'string') return fail('INVALID', 'offerId required');
      return { type: c.type, offerId: c.offerId };
    default:
      return parseWorldCommand(c) ?? fail('UNKNOWN_COMMAND', `Unknown or unsupported command type ${String(c.type)}`);
  }
}

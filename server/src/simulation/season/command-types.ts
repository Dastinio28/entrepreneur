/**
 * Command catalog and the result type shared by every command handler.
 */
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import type { FounderActivity, PartnershipKind } from './state.ts';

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
  | { type: 'SET_EMPLOYEE_SALARY'; employeeId: string; salaryCents: number }
  | WorldCommand;

export type InteractionKind = 'talk' | 'compliment' | 'insult';

/** Round 4 commands: founder activity and the social layer (ECONOMY_RULES 32-33). */
export type WorldCommand =
  | { type: 'MEET_CLIENTS' }
  | { type: 'SOCIAL_INTERACT'; targetId: string; kind: InteractionKind }
  | { type: 'SEND_FRIEND_REQUEST'; targetId: string }
  | { type: 'RESPOND_FRIEND_REQUEST'; fromId: string; accept: boolean }
  | { type: 'DECLARE_RIVALRY'; targetId: string }
  | { type: 'MAKE_PEACE'; targetId: string }
  | { type: 'RESPOND_PEACE'; fromId: string; accept: boolean }
  | { type: 'PROPOSE_PARTNERSHIP'; targetId: string; kind: PartnershipKind; days: number; budgetCents: number }
  | { type: 'RESPOND_PARTNERSHIP'; partnershipId: string; accept: boolean }
  | { type: 'END_PARTNERSHIP'; partnershipId: string }
  | { type: 'OFFER_FOUNDER_LOAN'; targetId: string; amountCents: number; rateBp: number; termDays: number; fromPersonal: boolean | null }
  | { type: 'RESPOND_FOUNDER_LOAN'; loanId: string; accept: boolean }
  | { type: 'POACH_EMPLOYEE'; targetId: string; employeeId: string; salaryCents: number }
  | { type: 'RETENTION_BONUS'; employeeId: string; bonusCents: number }
  | { type: 'SMEAR_CAMPAIGN'; targetId: string; budgetCents: number }
  | { type: 'PR_RESPONSE'; campaignId: string; budgetCents: number }
  | { type: 'DECLARE_PRICE_WAR'; targetId: string; segmentId: SegmentId }
  | { type: 'FOUNDER_ACTIVITY'; activity: FounderActivity; placeId: string | null };

/** `id` is the id of the product, employee, offer or loan the command created or affected; `message` is human wording. */
export type CommandResult = { ok: true; id?: string; message?: string } | { ok: false; code: string; message: string };

export function fail(code: string, message: string): CommandResult {
  return { ok: false, code, message };
}

/**
 * Validation of the round 4 commands (founder activity and the social layer) from untrusted input.
 * Returns undefined for a type this parser does not know.
 */
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { FOUNDER_ACTIVITIES } from '../../../../shared/schemas/data/founder-needs.ts';
import { fail } from './command-types.ts';
import type { Command, CommandResult, InteractionKind } from './command-types.ts';
import type { FounderActivity, PartnershipKind } from './state.ts';

const isInt = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v);
const isId = (v: unknown): v is string => typeof v === 'string' && v.length >= 1 && v.length <= 64;
const isBool = (v: unknown): v is boolean => typeof v === 'boolean';

const INTERACTIONS: readonly InteractionKind[] = ['talk', 'compliment', 'insult'];
const PARTNERSHIPS: readonly PartnershipKind[] = ['co_marketing', 'referral'];

export function parseWorldCommand(c: Record<string, unknown>): Command | CommandResult | undefined {
  switch (c.type) {
    case 'MEET_CLIENTS':
      return { type: 'MEET_CLIENTS' };
    case 'SOCIAL_INTERACT':
      if (!isId(c.targetId) || !INTERACTIONS.includes(c.kind as InteractionKind)) return fail('INVALID', 'targetId and kind (talk, compliment, insult) required');
      return { type: 'SOCIAL_INTERACT', targetId: c.targetId, kind: c.kind as InteractionKind };
    case 'SEND_FRIEND_REQUEST':
    case 'DECLARE_RIVALRY':
    case 'MAKE_PEACE':
      if (!isId(c.targetId)) return fail('INVALID', 'targetId required');
      return { type: c.type, targetId: c.targetId };
    case 'RESPOND_FRIEND_REQUEST':
    case 'RESPOND_PEACE':
      if (!isId(c.fromId) || !isBool(c.accept)) return fail('INVALID', 'fromId and accept required');
      return { type: c.type, fromId: c.fromId, accept: c.accept };
    case 'PROPOSE_PARTNERSHIP': {
      const budget = c.budgetCents ?? 0;
      if (!isId(c.targetId) || !PARTNERSHIPS.includes(c.kind as PartnershipKind) || !isInt(c.days) || !isInt(budget)) {
        return fail('INVALID', 'targetId, kind (co_marketing, referral), days and budgetCents required');
      }
      return { type: 'PROPOSE_PARTNERSHIP', targetId: c.targetId, kind: c.kind as PartnershipKind, days: c.days, budgetCents: budget };
    }
    case 'RESPOND_PARTNERSHIP':
      if (!isId(c.partnershipId) || !isBool(c.accept)) return fail('INVALID', 'partnershipId and accept required');
      return { type: 'RESPOND_PARTNERSHIP', partnershipId: c.partnershipId, accept: c.accept };
    case 'END_PARTNERSHIP':
      if (!isId(c.partnershipId)) return fail('INVALID', 'partnershipId required');
      return { type: 'END_PARTNERSHIP', partnershipId: c.partnershipId };
    case 'OFFER_FOUNDER_LOAN':
      if (!isId(c.targetId) || !isInt(c.amountCents) || !isInt(c.rateBp) || !isInt(c.termDays) || (c.fromPersonal !== undefined && !isBool(c.fromPersonal))) {
        return fail('INVALID', 'targetId, amountCents, rateBp and termDays required');
      }
      return { type: 'OFFER_FOUNDER_LOAN', targetId: c.targetId, amountCents: c.amountCents, rateBp: c.rateBp, termDays: c.termDays, fromPersonal: (c.fromPersonal as boolean | undefined) ?? null };
    case 'RESPOND_FOUNDER_LOAN':
      if (!isId(c.loanId) || !isBool(c.accept)) return fail('INVALID', 'loanId and accept required');
      return { type: 'RESPOND_FOUNDER_LOAN', loanId: c.loanId, accept: c.accept };
    case 'POACH_EMPLOYEE':
      if (!isId(c.targetId) || !isId(c.employeeId) || !isInt(c.salaryCents)) return fail('INVALID', 'targetId, employeeId and salaryCents required');
      return { type: 'POACH_EMPLOYEE', targetId: c.targetId, employeeId: c.employeeId, salaryCents: c.salaryCents };
    case 'RETENTION_BONUS':
      if (!isId(c.employeeId) || !isInt(c.bonusCents)) return fail('INVALID', 'employeeId and bonusCents required');
      return { type: 'RETENTION_BONUS', employeeId: c.employeeId, bonusCents: c.bonusCents };
    case 'SMEAR_CAMPAIGN':
      if (!isId(c.targetId) || !isInt(c.budgetCents)) return fail('INVALID', 'targetId and budgetCents required');
      return { type: 'SMEAR_CAMPAIGN', targetId: c.targetId, budgetCents: c.budgetCents };
    case 'PR_RESPONSE':
      if (!isId(c.campaignId) || !isInt(c.budgetCents)) return fail('INVALID', 'campaignId and budgetCents required');
      return { type: 'PR_RESPONSE', campaignId: c.campaignId, budgetCents: c.budgetCents };
    case 'DECLARE_PRICE_WAR':
      if (!isId(c.targetId) || !(SEGMENT_IDS as readonly unknown[]).includes(c.segmentId)) return fail('INVALID', 'targetId and a known segmentId required');
      return { type: 'DECLARE_PRICE_WAR', targetId: c.targetId, segmentId: c.segmentId as SegmentId };
    case 'FOUNDER_ACTIVITY':
      if (!(FOUNDER_ACTIVITIES as readonly unknown[]).includes(c.activity) || (c.placeId !== undefined && c.placeId !== null && !isId(c.placeId))) {
        return fail('INVALID', 'activity required');
      }
      return { type: 'FOUNDER_ACTIVITY', activity: c.activity as FounderActivity, placeId: (c.placeId as string | null | undefined) ?? null };
    default:
      return undefined;
  }
}

/**
 * Partnerships between friends (ECONOMY_RULES 33.3): co-marketing (each side pays half the budget,
 * both get the awareness of the whole budget) and referral (a share of each other's new customers in
 * the segments both serve). Postings are balanced per entity.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { socialRules } from '../world/world-data.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { isParticipant, otherParticipant } from './commands-social.ts';
import { entry, line, newId } from './helpers.ts';
import { notify } from './notifications.ts';
import { cashOf, companyById } from './queries.ts';
import { adjustReputation, adjustScore, areFriends, founderLabel, pushFeed, socialOf } from './social-state.ts';
import type { Company, Partnership, Participant, SeasonState } from './state.ts';

type Of<T extends WorldCommand['type']> = Extract<WorldCommand, { type: T }>;

export function activeCompanyOf(state: SeasonState, p: Participant): Company | undefined {
  const c = p.companyId === null ? undefined : companyById(state, p.companyId);
  return c !== undefined && c.status === 'active' ? c : undefined;
}

function openCount(state: SeasonState, participantId: string): number {
  return socialOf(state).partnerships.filter((x) => (x.status === 'active' || x.status === 'proposed') && (x.proposerId === participantId || x.partnerId === participantId)).length;
}

export function proposePartnership(state: SeasonState, actor: Participant, company: Company, cmd: Of<'PROPOSE_PARTNERSHIP'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  if (activeCompanyOf(state, target) === undefined) return fail('TARGET_NO_COMPANY', 'That founder has no active company');
  if (!areFriends(state, actor.id, target.id)) return fail('NOT_FRIENDS', 'Partnerships are for friends');
  const rules = socialRules().partnership;
  if (cmd.days < rules.minDays || cmd.days > rules.maxDays) return fail('INVALID_DAYS', `Duration: ${rules.minDays} to ${rules.maxDays} days`);
  let budget = 0;
  if (cmd.kind === 'co_marketing') {
    budget = cmd.budgetCents;
    if (budget < rules.coMarketing.minBudgetCents || budget > rules.coMarketing.maxBudgetCents) return fail('INVALID_BUDGET', 'Co-marketing budget out of range');
    if (cashOf(state, company.id) < Math.ceil(budget / 2)) return fail('INSUFFICIENT_FUNDS', 'Not enough cash for your half of the budget');
  } else if (cmd.budgetCents !== 0) {
    return fail('INVALID_BUDGET', 'A referral partnership has no budget');
  }
  if (openCount(state, actor.id) >= rules.maxActivePerCompany || openCount(state, target.id) >= rules.maxActivePerCompany) {
    return fail('TOO_MANY_PARTNERSHIPS', `At most ${rules.maxActivePerCompany} partnerships at a time`);
  }
  const partnership: Partnership = {
    id: newId(state, 'partner'),
    kind: cmd.kind,
    proposerId: actor.id,
    partnerId: target.id,
    days: cmd.days,
    budgetCents: budget,
    status: 'proposed',
    createdDay: state.day,
    expiresDay: state.day + rules.proposalExpiresDays,
    startDay: null,
    endsDay: null,
  };
  socialOf(state).partnerships.push(partnership);
  const what = cmd.kind === 'co_marketing' ? `a co-marketing campaign (€${Math.round(budget / 100).toLocaleString('en-GB')} shared)` : 'a referral partnership';
  notify(state, target.id, { kind: 'partnership', severity: 'info', title: 'Partnership proposal', body: `${founderLabel(actor.id)} proposes ${what} for ${cmd.days} days.` });
  return { ok: true, id: partnership.id, message: 'Partnership proposed.' };
}

/** Co-marketing: each company pays its half of the budget (the proposer the rounded-up half). */
function payShares(state: SeasonState, p: Partnership, proposerCo: Company, partnerCo: Company): CommandResult | undefined {
  if (p.kind !== 'co_marketing') return undefined;
  const proposerShare = Math.ceil(p.budgetCents / 2);
  const partnerShare = p.budgetCents - proposerShare;
  if (cashOf(state, proposerCo.id) < proposerShare) return fail('PARTNER_CANNOT_PAY', 'Your partner no longer has the cash for their half');
  if (cashOf(state, partnerCo.id) < partnerShare) return fail('INSUFFICIENT_FUNDS', 'Not enough cash for your half of the budget');
  for (const [co, share] of [[proposerCo, proposerShare], [partnerCo, partnerShare]] as const) {
    entry(state, 'PARTNERSHIP_SPEND', 'Co-marketing campaign', [line(co.id, ACCOUNTS.MARKETING.code, share, 0), line(co.id, ACCOUNTS.CASH.code, 0, share)]);
  }
  return undefined;
}

export function respondPartnership(state: SeasonState, actor: Participant, cmd: Of<'RESPOND_PARTNERSHIP'>): CommandResult {
  const p = socialOf(state).partnerships.find((x) => x.id === cmd.partnershipId && x.partnerId === actor.id);
  if (p === undefined || p.status !== 'proposed' || p.expiresDay <= state.day) return fail('NOT_FOUND', 'No open partnership proposal with that id');
  if (!cmd.accept) {
    p.status = 'declined';
    notify(state, p.proposerId, { kind: 'partnership', severity: 'info', title: 'Partnership declined', body: `${founderLabel(actor.id)} declined your partnership proposal.` });
    return { ok: true, message: 'Partnership declined.' };
  }
  const proposer = state.participants.find((x) => x.id === p.proposerId)!;
  const proposerCo = activeCompanyOf(state, proposer);
  const partnerCo = activeCompanyOf(state, actor);
  if (proposerCo === undefined || partnerCo === undefined) return fail('NO_COMPANY', 'Both founders need an active company');
  if (!areFriends(state, actor.id, proposer.id)) return fail('NOT_FRIENDS', 'Partnerships are for friends');
  const paid = payShares(state, p, proposerCo, partnerCo);
  if (paid !== undefined) return paid;
  p.status = 'active';
  p.startDay = state.day;
  p.endsDay = state.day + p.days;
  adjustScore(state, actor.id, proposer.id, socialRules().partnership.relationOnAccept);
  pushFeed(state, 'partnership', `${founderLabel(proposer.id)} and ${founderLabel(actor.id)} started a ${p.kind === 'co_marketing' ? 'co-marketing' : 'referral'} partnership.`);
  notify(state, p.proposerId, { kind: 'partnership', severity: 'info', title: 'Partnership accepted', body: `${founderLabel(actor.id)} accepted your partnership. It runs for ${p.days} days.` });
  return { ok: true, id: p.id, message: 'Partnership started.' };
}

export function endPartnership(state: SeasonState, actor: Participant, cmd: Of<'END_PARTNERSHIP'>): CommandResult {
  const p = socialOf(state).partnerships.find((x) => x.id === cmd.partnershipId && (x.proposerId === actor.id || x.partnerId === actor.id));
  if (p === undefined || (p.status !== 'active' && p.status !== 'proposed')) return fail('NOT_FOUND', 'No running partnership with that id');
  const wasActive = p.status === 'active';
  p.status = 'ended';
  p.endsDay = state.day;
  const other = p.proposerId === actor.id ? p.partnerId : p.proposerId;
  if (wasActive) notify(state, other, { kind: 'partnership', severity: 'warning', title: 'Partnership ended', body: `${founderLabel(actor.id)} ended your partnership early.` });
  return { ok: true, message: wasActive ? 'Partnership ended.' : 'Proposal withdrawn.' };
}

/** Daily: proposals expire, finished partnerships close and both founders gain reputation. */
export function settlePartnerships(state: SeasonState): void {
  const rules = socialRules();
  for (const p of socialOf(state).partnerships) {
    if (p.status === 'proposed' && p.expiresDay <= state.day) p.status = 'expired';
    if (p.status === 'active' && p.endsDay !== null && p.endsDay <= state.day) {
      p.status = 'ended';
      adjustReputation(state, p.proposerId, rules.reputation.partnershipCompleted);
      adjustReputation(state, p.partnerId, rules.reputation.partnershipCompleted);
      pushFeed(state, 'partnership', `${founderLabel(p.proposerId)} and ${founderLabel(p.partnerId)} completed their partnership.`);
    }
  }
  // Keep the list short: finished entries older than 60 days are dropped.
  const social = socialOf(state);
  social.partnerships = social.partnerships.filter((p) => p.status === 'active' || p.status === 'proposed' || (p.endsDay ?? p.expiresDay) > state.day - 60);
}

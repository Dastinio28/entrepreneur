/**
 * Social commands (ECONOMY_RULES 33.1-33.2): proximity interactions, friend requests, declared
 * rivalries and peace. Proximity and blocking are checked by the gateway for human seats (the
 * simulation has no positions); everything here is deterministic.
 */
import { placeById, socialRules } from '../world/world-data.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { awakeCheck, founderFor } from './commands-founder.ts';
import { notify } from './notifications.ts';
import {
  adjustReputation,
  adjustScore,
  cooldownReady,
  founderLabel,
  isNetworkingHour,
  pushFeed,
  scoreOf,
  setScore,
  socialOf,
  startCooldown,
  tierOf,
} from './social-state.ts';
import type { Participant, SeasonState } from './state.ts';

type Of<T extends WorldCommand['type']> = Extract<WorldCommand, { type: T }>;

/** The other participant of a social command, or an error (unknown, or yourself). */
export function otherParticipant(state: SeasonState, actor: Participant, targetId: string): Participant | CommandResult {
  if (targetId === actor.id) return fail('INVALID_TARGET', 'You cannot do that to yourself');
  const target = state.participants.find((p) => p.id === targetId);
  return target ?? fail('UNKNOWN_PARTICIPANT', 'That founder is not in this season');
}

export function isParticipant(x: Participant | CommandResult): x is Participant {
  return 'personEntityId' in x;
}

function talkDelta(state: SeasonState, actorPlaceId: string | null): number {
  const rules = socialRules().interact;
  const kind = actorPlaceId === null ? '' : (placeById(actorPlaceId)?.kind ?? '');
  if (kind === 'plaza') return rules.talk.plazaDelta + (isNetworkingHour(state.hour ?? 0) ? rules.networkingBonus : 0);
  if (kind === 'cafe') return rules.talk.cafeDelta;
  return rules.talk.delta;
}

export function socialInteract(state: SeasonState, actor: Participant, cmd: Of<'SOCIAL_INTERACT'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  const me = founderFor(state, actor.id);
  const them = founderFor(state, target.id);
  const awake = awakeCheck(state, me, 'you') ?? awakeCheck(state, them, 'target');
  if (awake !== undefined) return awake;
  if (!cooldownReady(state, actor.id, target.id, cmd.kind)) return fail('COOLDOWN', 'Give it some time before doing that again');
  const rules = socialRules();
  let delta: number;
  let cooldown: number;
  if (cmd.kind === 'talk') {
    delta = talkDelta(state, me.placeId);
    cooldown = rules.interact.talk.cooldownHours;
  } else if (cmd.kind === 'compliment') {
    delta = rules.interact.compliment.delta;
    cooldown = rules.interact.compliment.cooldownHours;
    adjustReputation(state, target.id, rules.reputation.complimentTarget);
    notify(state, target.id, { kind: 'social', severity: 'info', title: 'Compliment', body: `${founderLabel(actor.id)} complimented you.` });
  } else {
    delta = rules.interact.insult.delta;
    cooldown = rules.interact.insult.cooldownHours;
    them.mental = Math.max(0, them.mental + rules.interact.insult.targetMental);
    adjustReputation(state, actor.id, rules.reputation.insultActor);
    notify(state, target.id, { kind: 'social', severity: 'warning', title: 'Insulted', body: `${founderLabel(actor.id)} insulted you.` });
  }
  const score = adjustScore(state, actor.id, target.id, delta);
  startCooldown(state, actor.id, target.id, cmd.kind, cooldown);
  return { ok: true, message: `Relation ${delta >= 0 ? '+' : ''}${delta}: now ${score} (${tierOf(score)}).` };
}

function purgeExpired(state: SeasonState): void {
  const social = socialOf(state);
  social.friendRequests = social.friendRequests.filter((r) => r.expiresDay > state.day);
  social.peaceProposals = social.peaceProposals.filter((r) => r.expiresDay > state.day);
}

function befriend(state: SeasonState, a: string, b: string): CommandResult {
  const social = socialOf(state);
  social.friendRequests = social.friendRequests.filter((r) => !((r.fromId === a && r.toId === b) || (r.fromId === b && r.toId === a)));
  const score = setScore(state, a, b, Math.max(scoreOf(state, a, b), socialRules().friendRequest.acceptedScore));
  pushFeed(state, 'friendship', `${founderLabel(a)} and ${founderLabel(b)} are now friends.`);
  return { ok: true, message: `You are now friends (relation ${score}).` };
}

export function sendFriendRequest(state: SeasonState, actor: Participant, cmd: Of<'SEND_FRIEND_REQUEST'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  purgeExpired(state);
  const rules = socialRules();
  const score = scoreOf(state, actor.id, target.id);
  if (score >= rules.tiers.friendMin) return fail('ALREADY_FRIENDS', 'You are already friends');
  if (score < rules.friendRequest.minScore) return fail('RELATION_TOO_LOW', `Get to know each other first (relation ${score}, ${rules.friendRequest.minScore} needed)`);
  const social = socialOf(state);
  if (social.friendRequests.some((r) => r.fromId === target.id && r.toId === actor.id)) return befriend(state, actor.id, target.id);
  if (social.friendRequests.some((r) => r.fromId === actor.id && r.toId === target.id)) return fail('ALREADY_REQUESTED', 'Your request is waiting for an answer');
  social.friendRequests.push({ fromId: actor.id, toId: target.id, expiresDay: state.day + rules.friendRequest.expiresDays });
  notify(state, target.id, { kind: 'friend_request', severity: 'info', title: 'Friend request', body: `${founderLabel(actor.id)} would like to be your friend.` });
  return { ok: true, message: 'Friend request sent.' };
}

export function respondFriendRequest(state: SeasonState, actor: Participant, cmd: Of<'RESPOND_FRIEND_REQUEST'>): CommandResult {
  purgeExpired(state);
  const social = socialOf(state);
  const request = social.friendRequests.find((r) => r.fromId === cmd.fromId && r.toId === actor.id);
  if (request === undefined) return fail('NOT_FOUND', 'No friend request from that founder');
  if (!cmd.accept) {
    social.friendRequests = social.friendRequests.filter((r) => r !== request);
    return { ok: true, message: 'Friend request declined.' };
  }
  notify(state, cmd.fromId, { kind: 'friend_request', severity: 'info', title: 'Friend request accepted', body: `${founderLabel(actor.id)} accepted your friend request.` });
  return befriend(state, actor.id, cmd.fromId);
}

export function declareRivalry(state: SeasonState, actor: Participant, cmd: Of<'DECLARE_RIVALRY'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  const rules = socialRules();
  if (scoreOf(state, actor.id, target.id) <= rules.rivalry.scoreCap) return fail('ALREADY_RIVALS', 'You are already rivals');
  const social = socialOf(state);
  social.friendRequests = social.friendRequests.filter((r) => !((r.fromId === actor.id && r.toId === target.id) || (r.fromId === target.id && r.toId === actor.id)));
  setScore(state, actor.id, target.id, Math.min(scoreOf(state, actor.id, target.id), rules.rivalry.scoreCap));
  adjustReputation(state, actor.id, rules.reputation.declareRivalry);
  pushFeed(state, 'rivalry', `${founderLabel(actor.id)} declared a rivalry with ${founderLabel(target.id)}.`);
  notify(state, target.id, { kind: 'social', severity: 'warning', title: 'Rivalry declared', body: `${founderLabel(actor.id)} declared a rivalry with you.` });
  return { ok: true, message: 'Rivalry declared. Everyone knows.' };
}

function settlePeace(state: SeasonState, a: string, b: string): CommandResult {
  const social = socialOf(state);
  social.peaceProposals = social.peaceProposals.filter((r) => !((r.fromId === a && r.toId === b) || (r.fromId === b && r.toId === a)));
  setScore(state, a, b, 0);
  for (const h of social.hostile) {
    const between = (h.byId === a && h.targetId === b) || (h.byId === b && h.targetId === a);
    if (between && h.kind === 'price_war' && h.status === 'active') {
      h.status = 'ended';
      h.endsDay = state.day;
    }
  }
  pushFeed(state, 'peace', `${founderLabel(a)} and ${founderLabel(b)} made peace.`);
  return { ok: true, message: 'Peace made. The relation is back to neutral.' };
}

export function makePeace(state: SeasonState, actor: Participant, cmd: Of<'MAKE_PEACE'>): CommandResult {
  const target = otherParticipant(state, actor, cmd.targetId);
  if (!isParticipant(target)) return target;
  purgeExpired(state);
  if (scoreOf(state, actor.id, target.id) >= 0) return fail('NOT_RIVALS', 'There is no conflict to settle');
  const social = socialOf(state);
  if (social.peaceProposals.some((r) => r.fromId === target.id && r.toId === actor.id)) return settlePeace(state, actor.id, target.id);
  if (social.peaceProposals.some((r) => r.fromId === actor.id && r.toId === target.id)) return fail('ALREADY_REQUESTED', 'Your peace proposal is waiting for an answer');
  social.peaceProposals.push({ fromId: actor.id, toId: target.id, expiresDay: state.day + socialRules().peace.expiresDays });
  notify(state, target.id, { kind: 'social', severity: 'info', title: 'Peace proposal', body: `${founderLabel(actor.id)} proposes to make peace.` });
  return { ok: true, message: 'Peace proposal sent.' };
}

export function respondPeace(state: SeasonState, actor: Participant, cmd: Of<'RESPOND_PEACE'>): CommandResult {
  purgeExpired(state);
  const social = socialOf(state);
  const proposal = social.peaceProposals.find((r) => r.fromId === cmd.fromId && r.toId === actor.id);
  if (proposal === undefined) return fail('NOT_FOUND', 'No peace proposal from that founder');
  if (!cmd.accept) {
    social.peaceProposals = social.peaceProposals.filter((r) => r !== proposal);
    return { ok: true, message: 'Peace proposal rejected.' };
  }
  notify(state, cmd.fromId, { kind: 'social', severity: 'info', title: 'Peace accepted', body: `${founderLabel(actor.id)} accepted your peace proposal.` });
  return settlePeace(state, actor.id, cmd.fromId);
}


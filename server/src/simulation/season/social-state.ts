/**
 * Social state helpers (ECONOMY_RULES 33): pair relation scores (-100..+100) and their tiers, public
 * reputation (0..100), interaction cooldowns and the public social feed. Pure, no I/O.
 */
import { socialRules } from '../world/world-data.ts';
import type { SeasonState, SocialState } from './state.ts';

export type RelationTier = 'enemy' | 'rival' | 'neutral' | 'acquaintance' | 'friend' | 'ally';

export function socialOf(state: SeasonState): SocialState {
  state.social ??= { relations: {}, cooldowns: {}, friendRequests: [], peaceProposals: [], partnerships: [], founderLoans: [], hostile: [], reputation: {}, feed: [] };
  return state.social;
}

export function pairKey(a: string, b: string): string {
  return a < b ? `${a}|${b}` : `${b}|${a}`;
}

export function scoreOf(state: SeasonState, a: string, b: string): number {
  return state.social?.relations[pairKey(a, b)] ?? 0;
}

export function setScore(state: SeasonState, a: string, b: string, score: number): number {
  const value = Math.max(-100, Math.min(100, Math.round(score)));
  socialOf(state).relations[pairKey(a, b)] = value;
  return value;
}

export function adjustScore(state: SeasonState, a: string, b: string, delta: number): number {
  return setScore(state, a, b, scoreOf(state, a, b) + delta);
}

/** enemy <= -60 < rival <= -20 < neutral < 20 <= acquaintance < 50 <= friend < 80 <= ally. */
export function tierOf(score: number): RelationTier {
  const t = socialRules().tiers;
  if (score <= t.enemyMax) return 'enemy';
  if (score <= t.rivalMax) return 'rival';
  if (score >= t.allyMin) return 'ally';
  if (score >= t.friendMin) return 'friend';
  if (score >= t.acquaintanceMin) return 'acquaintance';
  return 'neutral';
}

export function areFriends(state: SeasonState, a: string, b: string): boolean {
  return scoreOf(state, a, b) >= socialRules().tiers.friendMin;
}

export function areRivals(state: SeasonState, a: string, b: string): boolean {
  return scoreOf(state, a, b) <= socialRules().tiers.rivalMax;
}

/** Friends and acquaintances may send each other private messages. */
export function knowEachOther(state: SeasonState, a: string, b: string): boolean {
  return scoreOf(state, a, b) >= socialRules().tiers.acquaintanceMin;
}

export function reputationOf(state: SeasonState, participantId: string): number {
  return state.social?.reputation[participantId] ?? socialRules().reputation.start;
}

export function adjustReputation(state: SeasonState, participantId: string, delta: number): void {
  socialOf(state).reputation[participantId] = Math.max(0, Math.min(100, reputationOf(state, participantId) + delta));
}

const cooldownKey = (actor: string, target: string, kind: string) => `${actor}>${target}:${kind}`;

export function currentTick(state: SeasonState): number {
  return state.day * 24 + (state.hour ?? 0);
}

/** True when the actor may do `kind` to the target again (per-pair cooldown in game hours). */
export function cooldownReady(state: SeasonState, actor: string, target: string, kind: string): boolean {
  return (state.social?.cooldowns[cooldownKey(actor, target, kind)] ?? 0) <= currentTick(state);
}

export function startCooldown(state: SeasonState, actor: string, target: string, kind: string, hours: number): void {
  const social = socialOf(state);
  social.cooldowns[cooldownKey(actor, target, kind)] = currentTick(state) + hours;
  // Keep the map small: forget cooldowns that already ended.
  const now = currentTick(state);
  for (const [k, until] of Object.entries(social.cooldowns)) if (until <= now) delete social.cooldowns[k];
}

/** Adds a public line to the social news feed (last `feedKept` items). */
export function pushFeed(state: SeasonState, kind: string, text: string): void {
  const social = socialOf(state);
  social.feed.push({ day: state.day, hour: state.hour ?? 0, text, kind });
  const keep = socialRules().feedKept;
  if (social.feed.length > keep) social.feed = social.feed.slice(-keep);
}

/**
 * A mention of a participant in stored text (`{@seat1}`). The simulation does not know account display
 * names, so feed and notification texts store mentions and the view resolves them (`resolveMentions`).
 */
export function founderLabel(participantId: string): string {
  return `{@${participantId}}`;
}

/** Replaces `{@id}` mentions with display names. */
export function resolveMentions(text: string, name: (participantId: string) => string): string {
  return text.replace(/\{@([A-Za-z0-9_.-]+)\}/g, (_m, id: string) => name(id));
}

/** True during the plaza networking hours (12:00-14:00 and 18:00-20:00 by default). */
export function isNetworkingHour(hour: number): boolean {
  return socialRules().interact.networkingHours.some(([from, to]) => hour >= from && hour < to);
}

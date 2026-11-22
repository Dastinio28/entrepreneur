/**
 * Social AI (AI_DESIGN 11): deterministic and sparing. AI founders chat with whoever shares their
 * café, gym, park or plaza (on some days only), answer requests and proposals every evening, counter
 * hostile actions when they can afford it, and only the aggressive competitor starts conflicts: one
 * declared rivalry, then at most a price war every 60 days, a smear every 90 and a poaching attempt
 * every 120. Every decision is an ordinary command through `applyCommand`.
 */
import type { SegmentId } from '../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../shared/constants/catalog-ids.ts';
import { aiProfile } from '../simulation/season/catalog.ts';
import { applyCommand, cashOf, companyById, monthlyBurnOf, monthlyPayrollOf, mrrOf, productsOf } from '../simulation/season/engine.ts';
import type { Command, CommandResult } from '../simulation/season/engine.ts';
import { founderOf } from '../simulation/season/founder-needs.ts';
import { areFriends, areRivals, scoreOf, socialOf } from '../simulation/season/social-state.ts';
import type { Company, Participant, SeasonState } from '../simulation/season/state.ts';
import { placeById } from '../simulation/world/world-data.ts';

export interface AiSocialLog {
  readonly day: number;
  readonly hour: number;
  readonly participantId: string;
  readonly command: Command;
  readonly result: CommandResult;
}

const SOCIAL_PLACE_KINDS = new Set(['cafe', 'plaza', 'gym', 'park']);
/** Hour of the evening review (requests, proposals, counters, aggressive moves). */
export const AI_SOCIAL_REVIEW_HOUR = 21;
/** AI founders stop small talk once a relation reaches this score: friendships beyond it are earned. */
const AI_TALK_SCORE_CAP = 60;

/** FNV-1a hash: deterministic per-pair decisions that do not consume the season RNG. */
function hash(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h;
}

function submit(state: SeasonState, p: Participant, command: Command, log: AiSocialLog[]): CommandResult {
  const result = applyCommand(state, p.id, command, 'ai');
  log.push({ day: state.day, hour: state.hour ?? 0, participantId: p.id, command, result });
  return result;
}

function activeCompany(state: SeasonState, p: Participant): Company | undefined {
  const c = p.companyId === null ? undefined : companyById(state, p.companyId);
  return c !== undefined && c.status === 'active' ? c : undefined;
}

/** AI founders at a social place sometimes talk to the founders who share it (one in five days per pair, up to friendship). */
function chatAtPlaces(state: SeasonState, log: AiSocialLog[]): void {
  const founders = state.founders ?? [];
  for (const me of state.participants) {
    if (me.kind !== 'ai') continue;
    const f = founderOf(state, me.id);
    if (f === undefined || f.placeId === null || f.activity === 'sleeping' || f.activity === 'burnout') continue;
    if (!SOCIAL_PLACE_KINDS.has(placeById(f.placeId)?.kind ?? '')) continue;
    for (const other of founders) {
      if (other.participantId === me.id || other.placeId !== f.placeId || other.activity === 'sleeping' || other.activity === 'burnout') continue;
      if (hash(`${state.seed}:${state.day}:${state.hour ?? 0}:${me.id}:${other.participantId}`) % 5 !== 0) continue;
      const score = scoreOf(state, me.id, other.participantId);
      if (score >= AI_TALK_SCORE_CAP || areRivals(state, me.id, other.participantId)) continue;
      submit(state, me, { type: 'SOCIAL_INTERACT', targetId: other.participantId, kind: 'talk' }, log);
    }
  }
}

function answerRequests(state: SeasonState, me: Participant, company: Company | undefined, log: AiSocialLog[]): void {
  const social = socialOf(state);
  const aggressive = me.aiProfileId === 'aggressive_competitor';
  for (const r of social.friendRequests.filter((x) => x.toId === me.id && x.expiresDay > state.day)) {
    submit(state, me, { type: 'RESPOND_FRIEND_REQUEST', fromId: r.fromId, accept: !aggressive || scoreOf(state, me.id, r.fromId) >= 35 }, log);
  }
  for (const r of social.peaceProposals.filter((x) => x.toId === me.id && x.expiresDay > state.day)) {
    submit(state, me, { type: 'RESPOND_PEACE', fromId: r.fromId, accept: !aggressive || state.day % 2 === 0 }, log);
  }
  for (const p of social.partnerships.filter((x) => x.partnerId === me.id && x.status === 'proposed' && x.expiresDay > state.day)) {
    const affordable = company !== undefined && cashOf(state, company.id) >= Math.ceil(p.budgetCents / 2) * 4;
    submit(state, me, { type: 'RESPOND_PARTNERSHIP', partnershipId: p.id, accept: company !== undefined && (p.kind === 'referral' || affordable) }, log);
  }
  for (const loan of social.founderLoans.filter((l) => l.borrowerId === me.id && l.status === 'offered' && l.expiresDay > state.day)) {
    const profile = me.aiProfileId === null ? undefined : aiProfile(me.aiProfileId);
    const net = company === undefined ? 0 : monthlyBurnOf(state, company) - mrrOf(state, company);
    const runway = company === undefined || net <= 0 ? 99 : cashOf(state, company.id) / net;
    const wanted = company !== undefined && profile !== undefined && loan.rateBp <= 1500 && runway < profile.minRunwayMonths + 3;
    submit(state, me, { type: 'RESPOND_FOUNDER_LOAN', loanId: loan.id, accept: wanted }, log);
  }
}

/** Counters: a retention bonus for a poached employee, a PR response to a smear, when cash allows. */
function counterHostile(state: SeasonState, me: Participant, company: Company, log: AiSocialLog[]): void {
  const cushion = monthlyPayrollOf(company) * 3;
  for (const h of socialOf(state).hostile.filter((x) => x.targetId === me.id)) {
    if (h.kind === 'poach' && h.status === 'pending' && h.retentionBonusCents === 0) {
      const e = company.employees.find((x) => x.id === h.employeeId);
      if (e !== undefined && cashOf(state, company.id) > cushion + e.salaryCents) submit(state, me, { type: 'RETENTION_BONUS', employeeId: e.id, bonusCents: e.salaryCents }, log);
    }
    if (h.kind === 'smear' && h.status === 'active' && h.prBudgetCents === 0) {
      const budget = Math.floor(h.budgetCents / 2);
      if (budget > 0 && cashOf(state, company.id) > cushion + budget) submit(state, me, { type: 'PR_RESPONSE', campaignId: h.id, budgetCents: budget }, log);
    }
  }
}

function sharedSegment(state: SeasonState, a: Company, b: Company): SegmentId | undefined {
  return SEGMENT_IDS.find((s) => productsOf(state, a).some((p) => p.segments.includes(s)) && productsOf(state, b).some((p) => p.segments.includes(s)));
}

/** Friendly AI: befriend good acquaintances; growth-minded profiles propose referral partnerships monthly. */
function befriend(state: SeasonState, me: Participant, index: number, company: Company | undefined, log: AiSocialLog[]): void {
  if (me.aiProfileId === 'aggressive_competitor' || (state.day + index) % 5 !== 0) return;
  const social = socialOf(state);
  for (const other of state.participants) {
    if (other.id === me.id) continue;
    const score = scoreOf(state, me.id, other.id);
    const pending = social.friendRequests.some((r) => (r.fromId === me.id && r.toId === other.id) || (r.fromId === other.id && r.toId === me.id));
    if (score >= 35 && !areFriends(state, me.id, other.id) && !pending) {
      submit(state, me, { type: 'SEND_FRIEND_REQUEST', targetId: other.id }, log);
      return;
    }
  }
  const growth = me.aiProfileId === 'growth_hacker' || me.aiProfileId === 'strategic_entrepreneur';
  if (!growth || company === undefined || (state.day + index) % 60 !== 0) return;
  const openOf = (id: string) => social.partnerships.some((p) => (p.status === 'active' || p.status === 'proposed') && (p.proposerId === id || p.partnerId === id));
  if (openOf(me.id)) return;
  for (const other of state.participants) {
    const theirs = activeCompany(state, other);
    if (other.id === me.id || theirs === undefined || !areFriends(state, me.id, other.id) || openOf(other.id)) continue;
    if (sharedSegment(state, company, theirs) === undefined) continue;
    submit(state, me, { type: 'PROPOSE_PARTNERSHIP', targetId: other.id, kind: 'referral', days: 30, budgetCents: 0 }, log);
    return;
  }
}

/** The aggressive competitor: one rivalry with the market leader it competes with, then rare hostile moves. */
function aggressiveMoves(state: SeasonState, me: Participant, index: number, company: Company, log: AiSocialLog[]): void {
  if (me.aiProfileId !== 'aggressive_competitor' || state.day < 90 || (state.day + index) % 7 !== 0) return;
  const others = state.participants.filter((o) => o.id !== me.id && activeCompany(state, o) !== undefined);
  let rival = others.find((o) => areRivals(state, me.id, o.id));
  if (rival === undefined) {
    const competitors = others.filter((o) => sharedSegment(state, company, activeCompany(state, o)!) !== undefined && !areFriends(state, me.id, o.id));
    competitors.sort((a, b) => mrrOf(state, activeCompany(state, b)!) - mrrOf(state, activeCompany(state, a)!) || a.id.localeCompare(b.id));
    if (competitors[0] !== undefined) submit(state, me, { type: 'DECLARE_RIVALRY', targetId: competitors[0].id }, log);
    return;
  }
  const theirs = activeCompany(state, rival)!;
  const hostile = socialOf(state).hostile;
  const recent = (kind: string, days: number) => hostile.some((h) => h.kind === kind && h.byId === me.id && h.startTick >= (state.day - days) * 24);
  const cash = cashOf(state, company.id);
  const comfortable = cash > monthlyBurnOf(state, company) * 2 + 100_000;
  const segment = sharedSegment(state, company, theirs);
  if (segment !== undefined && !recent('price_war', 60)) {
    submit(state, me, { type: 'DECLARE_PRICE_WAR', targetId: rival.id, segmentId: segment }, log);
    return;
  }
  if (comfortable && !recent('smear', 90)) {
    submit(state, me, { type: 'SMEAR_CAMPAIGN', targetId: rival.id, budgetCents: 100_000 }, log);
    return;
  }
  const dev = theirs.employees.find((e) => e.role === 'developer');
  if (comfortable && dev !== undefined && !recent('poach', 120) && company.employees.length < 25) {
    submit(state, me, { type: 'POACH_EMPLOYEE', targetId: rival.id, employeeId: dev.id, salaryCents: Math.round((dev.salaryCents * 1.15) / 1000) * 1000 }, log);
  }
}

/** One hour of social AI. Chats happen at any hour; the review runs once a day in the evening. */
export function runAiSocial(state: SeasonState, log: AiSocialLog[] = []): AiSocialLog[] {
  if (state.status !== 'running' || state.founders === undefined) return log;
  chatAtPlaces(state, log);
  if ((state.hour ?? 0) !== AI_SOCIAL_REVIEW_HOUR) return log;
  state.participants.forEach((me, index) => {
    if (me.kind !== 'ai') return;
    const company = activeCompany(state, me);
    answerRequests(state, me, company, log);
    if (company === undefined) return;
    counterHostile(state, me, company, log);
    befriend(state, me, index, company, log);
    aggressiveMoves(state, me, index, company, log);
  });
  return log;
}

/**
 * Economic effects of the social layer, applied by the daily and hourly steps (ECONOMY_RULES 33):
 * co-marketing awareness, referred customers, smear campaigns, price wars and poaching outcomes.
 * Every function is a no-op for a season without social state, so daily-only runs are unchanged.
 */
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { socialRules } from '../world/world-data.ts';
import { poachChanceBp } from './commands-hostile.ts';
import { withRng } from './helpers.ts';
import { notify } from './notifications.ts';
import { companyById, productsOf } from './queries.ts';
import { MAX_EMPLOYEES } from './rules.ts';
import { adjustScore, currentTick, founderLabel, pushFeed } from './social-state.ts';
import type { HostileAction, SeasonState } from './state.ts';

/** New customers per company and segment during one market day (filled by runMarket). */
export type MarketGains = Map<string, Partial<Record<SegmentId, number>>>;

function companyOfParticipant(state: SeasonState, participantId: string): string | null {
  return state.participants.find((p) => p.id === participantId)?.companyId ?? null;
}

/** Daily marketing spend equivalent a company receives from its running co-marketing partnerships. */
export function coMarketingDailyCents(state: SeasonState, companyId: string): number {
  if (state.social === undefined) return 0;
  let total = 0;
  for (const p of state.social.partnerships) {
    if (p.kind !== 'co_marketing' || p.status !== 'active') continue;
    const mine = companyOfParticipant(state, p.proposerId) === companyId || companyOfParticipant(state, p.partnerId) === companyId;
    if (mine) total += Math.floor(p.budgetCents / p.days);
  }
  return total;
}

/** Companies at price war with `companyId` in a segment. */
export function priceWarRivals(state: SeasonState, companyId: string, segment: SegmentId): string[] {
  if (state.social === undefined) return [];
  const out: string[] = [];
  for (const h of state.social.hostile) {
    if (h.kind !== 'price_war' || h.status !== 'active' || h.segmentId !== segment) continue;
    const a = companyOfParticipant(state, h.byId);
    const b = companyOfParticipant(state, h.targetId);
    if (a === companyId && b !== null) out.push(b);
    if (b === companyId && a !== null) out.push(a);
  }
  return out;
}

/** Referral partnerships: each side receives a share of the other's new customers in shared segments. */
export function applyReferrals(state: SeasonState, gains: MarketGains): void {
  if (state.social === undefined) return;
  const share = socialRules().partnership.referral.shareBp;
  for (const p of state.social.partnerships) {
    if (p.kind !== 'referral' || p.status !== 'active') continue;
    const a = companyOfParticipant(state, p.proposerId);
    const b = companyOfParticipant(state, p.partnerId);
    if (a === null || b === null) continue;
    p.carryMilli ??= {};
    for (const [to, from] of [[a, b], [b, a]] as const) {
      const receiver = companyById(state, to);
      if (receiver === undefined || receiver.status !== 'active') continue;
      for (const s of SEGMENT_IDS) {
        const target = productsOf(state, receiver).find((x) => x.status === 'live' && x.segments.includes(s));
        const sourceGain = gains.get(from)?.[s] ?? 0;
        if (target === undefined || sourceGain === 0) continue;
        const served = state.products.reduce((n, x) => n + x.customers[s], 0);
        const room = Math.max(0, state.market[s].potentialCustomers - served);
        const carry = (p.carryMilli[to] ?? 0) + Math.floor((sourceGain * 1000 * share) / 10_000);
        const referred = Math.min(room, Math.floor(carry / 1000));
        p.carryMilli[to] = carry - referred * 1000;
        target.customers[s] += referred;
        target.gainedThisMonth += referred;
      }
    }
  }
}

/** Running smear campaigns cut the target's awareness every day. */
export function applySmears(state: SeasonState): void {
  if (state.social === undefined) return;
  for (const h of state.social.hostile) {
    if (h.kind !== 'smear' || h.status !== 'active' || h.effectBp <= 0) continue;
    const companyId = companyOfParticipant(state, h.targetId);
    const company = companyId === null ? undefined : companyById(state, companyId);
    if (company === undefined) continue;
    for (const p of productsOf(state, company)) {
      for (const s of SEGMENT_IDS) p.awarenessBp[s] = Math.max(0, p.awarenessBp[s] - Math.floor((p.awarenessBp[s] * h.effectBp) / 10_000));
    }
  }
}

/** Smear campaigns and price wars end after their last day. */
export function expireHostile(state: SeasonState): void {
  if (state.social === undefined) return;
  for (const h of state.social.hostile) {
    if ((h.kind === 'smear' || h.kind === 'price_war') && h.status === 'active' && h.endsDay < state.day) h.status = 'ended';
  }
  // Finished actions stay visible for 30 days.
  state.social.hostile = state.social.hostile.filter((h) => h.status === 'active' || h.status === 'pending' || h.endsDay > state.day - 30);
}

function resolvePoach(state: SeasonState, h: HostileAction): void {
  const rules = socialRules().poach;
  const fromId = companyOfParticipant(state, h.targetId);
  const toId = companyOfParticipant(state, h.byId);
  const from = fromId === null ? undefined : companyById(state, fromId);
  const to = toId === null ? undefined : companyById(state, toId);
  const employee = from?.employees.find((e) => e.id === h.employeeId);
  h.endsDay = state.day;
  if (from === undefined || to === undefined || employee === undefined || to.status !== 'active' || to.employees.length >= MAX_EMPLOYEES) {
    h.status = 'failed';
    return;
  }
  const chance = poachChanceBp(employee.salaryCents, h.salaryCents, employee.motivation, h.retentionBonusCents);
  const roll = withRng(state, (rng) => rng.nextInt(0, 9999));
  if (roll < chance) {
    h.status = 'succeeded';
    from.employees = from.employees.filter((e) => e.id !== employee.id);
    to.employees.push({ ...employee, salaryCents: h.salaryCents, motivation: 75, hiredDay: state.day });
    adjustScore(state, h.byId, h.targetId, rules.relationSuccess);
    pushFeed(state, 'poach', `${founderLabel(h.byId)} hired ${employee.name} away from ${founderLabel(h.targetId)}.`);
    notify(state, h.targetId, { kind: 'hostile_action', severity: 'critical', title: 'Employee poached', body: `${employee.name} left for ${founderLabel(h.byId)}.` });
    notify(state, h.byId, { kind: 'hostile_action', severity: 'info', title: 'Poaching succeeded', body: `${employee.name} joined your company.` });
  } else {
    h.status = 'failed';
    adjustScore(state, h.byId, h.targetId, rules.relationFailure);
    pushFeed(state, 'poach', `${founderLabel(h.byId)} failed to hire ${employee.name} away from ${founderLabel(h.targetId)}.`);
    notify(state, h.targetId, { kind: 'hostile_action', severity: 'info', title: 'Employee stayed', body: `${employee.name} turned down the offer from ${founderLabel(h.byId)}.` });
    notify(state, h.byId, { kind: 'hostile_action', severity: 'info', title: 'Poaching failed', body: `${employee.name} turned down your offer.` });
  }
}

/** Resolves the poaching attempts whose day is over (checked every hour and at every day step). */
export function resolvePoaches(state: SeasonState): void {
  if (state.social === undefined) return;
  const now = currentTick(state);
  for (const h of state.social.hostile) {
    if (h.kind === 'poach' && h.status === 'pending' && h.resolvesTick !== null && h.resolvesTick <= now) resolvePoach(state, h);
  }
}

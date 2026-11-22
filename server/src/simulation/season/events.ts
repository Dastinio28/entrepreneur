/**
 * Dynamic season events (ECONOMY_RULES 22), driven by data/events/events.json.
 * An event triggers only when its preconditions hold on the current state. Templates whose
 * preconditions or effects the engine does not simulate yet (financing: loan rates, investor
 * appetite) are never triggered, so no event announces an effect that does not happen.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { Rng } from '../random/prng.ts';
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { balanceOf } from '../finance/ledger.ts';
import { entry, line } from './helpers.ts';
import { notifyCompany } from './notifications.ts';
import { cashOf, mrrOf, productsOf } from './queries.ts';
import type { ActiveEvent, SeasonState } from './state.ts';

interface EventTemplate {
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly scope: string;
  readonly preconditions: readonly { metric: string; operator: 'gte' | 'lte'; value: number }[];
  readonly effects: readonly { target: string; deltaBp: number }[];
  readonly durationDays: { min: number; max: number };
  readonly cooldownDays: number;
  readonly weight: number;
}

export const SUPPORTED_EFFECTS = new Set([
  'segment_demand',
  'hosting_cost',
  'quality_expectation',
  'obsolescence',
  'price_sensitivity',
  'bad_debt',
  'market_size',
  'marketing_efficiency',
  'churn',
  'salary_market',
  'customer_loss',
  'incident_cost',
  'collection_delay',
  'payout_hold',
]);
const SUPPORTED_METRICS = new Set(['elapsedDays', 'demandModifierBp', 'activeEventCount', 'segmentPenetrationBp']);

let templates: EventTemplate[] | undefined;

export function eventTemplates(): readonly EventTemplate[] {
  if (templates === undefined) {
    const file = join(import.meta.dirname, '..', '..', '..', '..', 'data', 'events', 'events.json');
    const all = (JSON.parse(readFileSync(file, 'utf8')) as { events: EventTemplate[] }).events;
    templates = all.filter(
      (t) => t.effects.every((e) => SUPPORTED_EFFECTS.has(e.target)) && t.preconditions.every((p) => SUPPORTED_METRICS.has(p.metric)),
    );
  }
  return templates;
}

/** Sum of active event deltas (bp) for a target, in a segment (null = a global-only lookup). */
export function modifierBp(state: SeasonState, target: string, segment: SegmentId | null): number {
  let total = 0;
  for (const event of state.events) {
    if (event.segment !== null && segment !== null && event.segment !== segment) continue;
    if (event.segment !== null && segment === null) continue;
    for (const effect of event.effects) if (effect.target === target) total += effect.deltaBp;
  }
  return total;
}

function metric(state: SeasonState, name: string, segment: SegmentId | null): number {
  switch (name) {
    case 'elapsedDays':
      return state.day;
    case 'activeEventCount':
      return state.events.length;
    case 'demandModifierBp':
      if (segment !== null) return modifierBp(state, 'segment_demand', segment);
      return Math.min(...SEGMENT_IDS.map((s) => modifierBp(state, 'segment_demand', s)));
    case 'segmentPenetrationBp': {
      const s = segment ?? 'freelancers';
      const served = state.products.reduce((n, p) => n + p.customers[s], 0);
      return Math.floor((served * 10000) / Math.max(1, state.market[s].potentialCustomers));
    }
    default:
      return 0;
  }
}

/**
 * One-time cash shocks that fire when an event starts (ECONOMY_RULES 22.4): customers lost at once
 * (`customer_loss`) and the emergency bill of an incident (`incident_cost`, a share of the month's MRR).
 */
export function applyOnsetEffects(state: SeasonState, event: ActiveEvent): void {
  for (const effect of event.effects) {
    if (effect.target === 'customer_loss') {
      for (const p of state.products) {
        if (p.status !== 'live') continue;
        for (const s of SEGMENT_IDS) {
          if (event.segment !== null && event.segment !== s) continue;
          const lost = Math.floor((p.customers[s] * effect.deltaBp) / 10000);
          p.customers[s] -= lost;
          p.lostThisMonth += lost;
        }
      }
    } else if (effect.target === 'incident_cost') {
      for (const company of state.companies) {
        if (company.status !== 'active') continue;
        const mrr = mrrOf(state, company);
        const bill = Math.floor((mrr * effect.deltaBp) / 10000);
        if (bill <= 0 || !productsOf(state, company).some((p) => p.status === 'live')) continue;
        entry(state, 'HOSTING_ACCRUAL', `${event.name}: emergency capacity and credits`, [
          line(company.id, ACCOUNTS.HOSTING_INFRASTRUCTURE.code, bill, 0),
          line(company.id, ACCOUNTS.ACCOUNTS_PAYABLE.code, 0, bill),
        ]);
        // The supplier is paid on the spot when cash allows; otherwise the bill waits on the books.
        const pay = Math.min(bill, cashOf(state, company.id), balanceOf(state.ledger, company.id, ACCOUNTS.ACCOUNTS_PAYABLE.code));
        if (pay > 0) entry(state, 'AP_PAYMENT', `${event.name}: supplier paid`, [line(company.id, ACCOUNTS.ACCOUNTS_PAYABLE.code, pay, 0), line(company.id, ACCOUNTS.CASH.code, 0, pay)]);
      }
    }
  }
}

/** Daily: expire finished events, then maybe trigger one new event (about one every 30 days). */
export function updateEvents(state: SeasonState, rng: Rng): void {
  const expired = state.events.filter((e) => e.endDay <= state.day);
  for (const e of expired) state.news.push({ day: state.day, text: `${e.name} is over.` });
  state.events = state.events.filter((e) => e.endDay > state.day);

  if (!rng.chance(33_333)) return;
  const candidates: { template: EventTemplate; segment: SegmentId | null }[] = [];
  for (const t of eventTemplates()) {
    if ((state.eventCooldowns[t.id] ?? 0) > state.day) continue;
    if (state.events.some((e) => e.id === t.id)) continue;
    let segment: SegmentId | null = null;
    if (t.scope === 'random_segment') segment = rng.pick(SEGMENT_IDS);
    else if ((SEGMENT_IDS as readonly string[]).includes(t.scope)) segment = t.scope as SegmentId;
    const ok = t.preconditions.every((p) => {
      const v = metric(state, p.metric, segment);
      return p.operator === 'gte' ? v >= p.value : v <= p.value;
    });
    if (ok) candidates.push({ template: t, segment });
  }
  if (candidates.length === 0) return;
  const totalWeight = candidates.reduce((n, c) => n + c.template.weight, 0);
  let roll = rng.nextInt(1, totalWeight);
  const chosen = candidates.find((c) => (roll -= c.template.weight) <= 0) ?? candidates[0]!;
  const t = chosen.template;
  const event: ActiveEvent = {
    id: t.id,
    name: t.name,
    description: t.description,
    startDay: state.day,
    endDay: state.day + rng.nextInt(t.durationDays.min, t.durationDays.max),
    segment: chosen.segment,
    effects: t.effects.map((e) => ({ target: e.target, deltaBp: e.deltaBp })),
  };
  state.events.push(event);
  state.eventCooldowns[t.id] = event.endDay + t.cooldownDays;
  state.news.push({ day: state.day, text: `${t.name}${chosen.segment ? ` (${chosen.segment})` : ''}: ${t.description}` });
  applyOnsetEffects(state, event);
  for (const company of state.companies) {
    if (company.status !== 'active') continue;
    const affected = event.segment === null || state.products.some((p) => p.companyId === company.id && p.status !== 'retired' && p.segments.includes(event.segment as SegmentId));
    if (affected) notifyCompany(state, company, { kind: 'event', severity: 'info', title: event.name, body: event.description });
  }
}

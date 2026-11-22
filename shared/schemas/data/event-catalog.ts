import { z } from 'zod';
import { SEGMENT_IDS } from '../../constants/catalog-ids.ts';
import {
  countSchema,
  dayRangeSchema,
  descriptionSchema,
  idSchema,
  nameSchema,
  positiveIntSchema,
  schemaVersionSchema,
} from './common.ts';

/**
 * Typed event effects. `deltaBp` is a relative change in basis points on the target
 * (for example -1800 = -18%), except `loan_rate`, where it is an absolute change of the
 * annual loan rate in basis points. Three targets are cash shocks (ECONOMY_RULES 22.4):
 * `customer_loss` is a one-time share of the segment's customers lost when the event starts,
 * `incident_cost` a one-time emergency bill of that share of each company's MRR, and
 * `collection_delay` extra days (deltaBp / 100) before invoices are collected and `payout_hold` extra
 * days before card payouts reach the bank.
 * See docs/ECONOMY_RULES.md, section "Dynamic events".
 */
export const EVENT_EFFECT_TARGETS = [
  'segment_demand',
  'market_size',
  'price_sensitivity',
  'quality_expectation',
  'churn',
  'hosting_cost',
  'bad_debt',
  'salary_market',
  'marketing_efficiency',
  'obsolescence',
  'loan_rate',
  'investor_appetite',
  'customer_loss',
  'incident_cost',
  'collection_delay',
  'payout_hold',
] as const;
export type EventEffectTarget = (typeof EVENT_EFFECT_TARGETS)[number];

/** Targets that can be limited to one customer segment. The others are always global. */
export const SEGMENT_SCOPED_EFFECT_TARGETS: readonly EventEffectTarget[] = [
  'segment_demand',
  'market_size',
  'price_sensitivity',
  'quality_expectation',
  'churn',
  'hosting_cost',
  'bad_debt',
  'customer_loss',
  'collection_delay',
];

export const EVENT_CATEGORIES = [
  'demand',
  'costs',
  'technology',
  'economy',
  'opportunity',
  'regulation',
  'consumer',
  'interest_rates',
] as const;
export type EventCategory = (typeof EVENT_CATEGORIES)[number];

/** `global` affects every segment, `random_segment` picks one at trigger time, or a fixed segment. */
export const EVENT_SCOPES = ['global', 'random_segment', ...SEGMENT_IDS] as const;
export type EventScope = (typeof EVENT_SCOPES)[number];

/** Season-state metrics an event precondition can test. */
export const PRECONDITION_METRICS = [
  'elapsedDays',
  'activeEventCount',
  'demandModifierBp',
  'loanRateDeltaBp',
  'segmentPenetrationBp',
] as const;
export type PreconditionMetric = (typeof PRECONDITION_METRICS)[number];

export const PRECONDITION_OPERATORS = ['gte', 'lte', 'eq'] as const;

const preconditionSchema = z.strictObject({
  metric: z.enum(PRECONDITION_METRICS),
  operator: z.enum(PRECONDITION_OPERATORS),
  value: z.int(),
});

const effectSchema = z.strictObject({
  target: z.enum(EVENT_EFFECT_TARGETS),
  deltaBp: z
    .int()
    .min(-10_000)
    .max(20_000)
    .refine((v) => v !== 0, { message: 'an effect must change something' }),
});

export const eventTemplateSchema = z
  .strictObject({
    id: idSchema,
    name: nameSchema,
    description: descriptionSchema,
    category: z.enum(EVENT_CATEGORIES),
    scope: z.enum(EVENT_SCOPES),
    preconditions: z.array(preconditionSchema),
    effects: z.array(effectSchema).min(1),
    durationDays: dayRangeSchema,
    cooldownDays: countSchema,
    weight: positiveIntSchema.max(100),
  })
  .superRefine((e, ctx) => {
    const targets = e.effects.map((x) => x.target);
    if (new Set(targets).size !== targets.length) {
      ctx.addIssue({ code: 'custom', message: 'an event may not list the same effect target twice' });
    }
    if (e.scope !== 'global') {
      for (const target of targets) {
        if (!SEGMENT_SCOPED_EFFECT_TARGETS.includes(target)) {
          ctx.addIssue({ code: 'custom', message: `target "${target}" cannot be limited to a segment` });
        }
      }
    }
  });
export type EventTemplate = z.infer<typeof eventTemplateSchema>;

export const eventCatalogSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    description: descriptionSchema,
    events: z.array(eventTemplateSchema).min(8).max(16),
  })
  .superRefine((catalog, ctx) => {
    const ids = catalog.events.map((e) => e.id);
    if (new Set(ids).size !== ids.length) {
      ctx.addIssue({ code: 'custom', message: 'event ids must be unique' });
    }
  });
export type EventCatalog = z.infer<typeof eventCatalogSchema>;

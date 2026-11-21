import { z } from 'zod';

/**
 * Shared building blocks for the data and rules schemas.
 * Numeric conventions follow docs/ECONOMY_RULES.md, section "Units and numeric conventions":
 * money in integer cents, ratios in basis points (bp), milli-units as integers.
 */

/** Every data and rules file declares the schema version it was written for. */
export const schemaVersionSchema = z.literal(1);

/** Non-negative safe integer. */
export const countSchema = z.int().min(0);

/** Strictly positive safe integer. */
export const positiveIntSchema = z.int().min(1);

/** Money in integer cents (never negative in data files). */
export const centsSchema = z.int().min(0);

/** A ratio between 0 and 100 percent, in basis points. */
export const bpSchema = z.int().min(0).max(10_000);

/** A signed adjustment in basis points (can exceed 100 percent). */
export const signedBpSchema = z.int().min(-1_000_000).max(1_000_000);

/** A snake_case catalog identifier. */
export const idSchema = z.string().regex(/^[a-z][a-z0-9_]*$/, 'ids are snake_case');

/** A short English display name. */
export const nameSchema = z.string().trim().min(1).max(60);

/** A one-sentence or short English description. */
export const descriptionSchema = z.string().trim().min(1).max(600);

/** A game-time duration range in days, min <= max. */
export const dayRangeSchema = z
  .strictObject({ min: positiveIntSchema, max: positiveIntSchema })
  .refine((r) => r.min <= r.max, { message: 'min must not exceed max' });

export const CRITERION_METRICS = [
  'mrrCents',
  'mrrGrowthBp',
  'monthlyChurnBp',
  'grossMarginBp',
  'teamSize',
  'marketShareBp',
  'runwayMonths',
  'payrollReliabilityBp',
] as const;
export type CriterionMetric = (typeof CRITERION_METRICS)[number];

/**
 * One scored criterion: the metric value is mapped linearly from `floor` (score 0) to
 * `ceiling` (score 10,000 bp) and clamped. `ceiling` below `floor` inverts the scale
 * (used for churn, where lower is better).
 */
export const scoredCriterionSchema = z
  .strictObject({
    metric: z.enum(CRITERION_METRICS),
    weightBp: bpSchema,
    floor: z.int(),
    ceiling: z.int(),
  })
  .refine((c) => c.floor !== c.ceiling, { message: 'floor and ceiling must differ' });
export type ScoredCriterion = z.infer<typeof scoredCriterionSchema>;

/** A list of scored criteria: metrics unique, weights summing to exactly 10,000 bp. */
export function scoredCriteriaSchema(minLength: number) {
  return z
    .array(scoredCriterionSchema)
    .min(minLength)
    .superRefine((list, ctx) => {
      const metrics = list.map((c) => c.metric);
      if (new Set(metrics).size !== metrics.length) {
        ctx.addIssue({ code: 'custom', message: 'criteria metrics must be unique' });
      }
      const total = list.reduce((sum, c) => sum + c.weightBp, 0);
      if (total !== 10_000) {
        ctx.addIssue({ code: 'custom', message: `criteria weights must sum to 10000 bp, got ${total}` });
      }
    });
}

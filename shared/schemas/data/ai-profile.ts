import { z } from 'zod';
import { AI_PROFILE_IDS } from '../../constants/catalog-ids.ts';
import { bpSchema, countSchema, descriptionSchema, nameSchema, schemaVersionSchema } from './common.ts';

/** A 0 to 100 behavioural dial. */
const dialSchema = z.int().min(0).max(100);

export const aiWeightsSchema = z
  .strictObject({
    growth: bpSchema,
    profitability: bpSchema,
    quality: bpSchema,
    marketShare: bpSchema,
    cashSafety: bpSchema,
  })
  .refine((w) => w.growth + w.profitability + w.quality + w.marketShare + w.cashSafety === 10_000, {
    message: 'AI objective weights must sum to 10000 bp',
  });
export type AiWeights = z.infer<typeof aiWeightsSchema>;

/**
 * One AI behaviour profile. The AI uses the same commands and rules as a human player;
 * these parameters only steer its decisions. See docs/AI_DESIGN.md.
 */
export const aiProfileSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  id: z.enum(AI_PROFILE_IDS),
  displayName: nameSchema,
  description: descriptionSchema,
  weights: aiWeightsSchema,
  /** Runway (months of burn covered by cash) the AI tries never to fall below. */
  minRunwayMonths: z.number().min(0).max(36),
  /** Largest share of monthly revenue the AI is willing to spend on marketing. */
  maxMarketingShareOfRevenueBp: z.int().min(0).max(20_000),
  /** Target price relative to the segment reference price; 10,000 = at the reference. */
  pricingStanceBp: z.int().min(5000).max(20_000),
  /** Share of discretionary spending that goes into product development. */
  rdShareBp: bpSchema,
  hiringAggressiveness: dialSchema,
  riskTolerance: dialSchema,
  financingAppetite: dialSchema,
  /** Hours between noticing a change and acting on it. */
  reactionDelayHours: countSchema.max(72),
  adaptivity: dialSchema,
  /** Game hour (0 to 23) at which the AI performs its daily review. */
  dailyReviewHour: z.int().min(0).max(23),
});
export type AiProfile = z.infer<typeof aiProfileSchema>;

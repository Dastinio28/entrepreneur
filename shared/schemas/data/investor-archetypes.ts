import { z } from 'zod';
import { INVESTOR_ARCHETYPE_IDS } from '../../constants/catalog-ids.ts';
import {
  bpSchema,
  centsSchema,
  descriptionSchema,
  nameSchema,
  schemaVersionSchema,
  scoredCriteriaSchema,
} from './common.ts';

const requirementsSchema = z.strictObject({
  requiresLiveProduct: z.boolean(),
  minMrrCents: centsSchema,
  /** Minimum annualised six-month MRR growth, or null when growth is not required. */
  minMrrGrowthBp: z.int().min(-10_000).max(100_000).nullable(),
  /** Maximum average monthly churn, or null when churn is not capped. */
  maxMonthlyChurnBp: bpSchema.min(1).nullable(),
  /** Minimum gross margin, or null when margin is not required. */
  minGrossMarginBp: bpSchema.nullable(),
});

export const investorArchetypeSchema = z
  .strictObject({
    id: z.enum(INVESTOR_ARCHETYPE_IDS),
    displayName: nameSchema,
    description: descriptionSchema,
    amountMinCents: centsSchema.min(1),
    amountMaxCents: centsSchema.min(1),
    /** Discount applied to the model equity value to obtain the pre-money valuation. */
    preMoneyDiscountBp: bpSchema.max(9000),
    /** Largest ownership share the investor takes in one round. */
    maxStakeBp: bpSchema.min(1).max(9000),
    requirements: requirementsSchema,
    /** Weighted criteria score (0 to 10,000 bp) needed to make an offer. */
    minScoreBp: bpSchema,
    criteria: scoredCriteriaSchema(7),
  })
  .superRefine((a, ctx) => {
    if (a.amountMinCents >= a.amountMaxCents) {
      ctx.addIssue({ code: 'custom', message: 'amountMinCents must be below amountMaxCents' });
    }
  });
export type InvestorArchetype = z.infer<typeof investorArchetypeSchema>;

export const investorArchetypesSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    description: descriptionSchema,
    archetypes: z.array(investorArchetypeSchema).length(INVESTOR_ARCHETYPE_IDS.length),
  })
  .superRefine((file, ctx) => {
    const ids = file.archetypes.map((a) => a.id);
    if (new Set(ids).size !== ids.length) {
      ctx.addIssue({ code: 'custom', message: 'archetype ids must be unique' });
    }
  });
export type InvestorArchetypes = z.infer<typeof investorArchetypesSchema>;

import { z } from 'zod';
import { ROLE_IDS } from '../../constants/catalog-ids.ts';
import {
  bpSchema,
  countSchema,
  dayRangeSchema,
  descriptionSchema,
  positiveIntSchema,
  schemaVersionSchema,
  signedBpSchema,
} from './common.ts';

const poolSchema = z.strictObject({
  roleId: z.enum(ROLE_IDS),
  /** Number of open candidates the pool is refilled to. */
  poolSize: positiveIntSchema.max(500),
  /** Most new candidates that may enter the pool per game day. */
  newCandidatesPerDayMax: positiveIntSchema.max(50),
  skillMean: z.int().min(0).max(100),
  skillStdDev: positiveIntSchema.max(50),
});

export const candidateGenerationSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    description: descriptionSchema,
    pools: z.array(poolSchema).length(ROLE_IDS.length),
    refreshHour: z.int().min(0).max(23),
    availabilityDays: dayRangeSchema,
    skill: z
      .strictObject({
        min: z.int().min(0).max(100),
        max: z.int().min(0).max(100),
        sampler: z.literal('irwin_hall_4'),
      })
      .refine((s) => s.min < s.max, { message: 'skill min must be below skill max' }),
    experience: z.strictObject({
      /** Skill level at which a candidate has zero expected years of experience. */
      skillAnchor: z.int().min(0).max(100),
      /** Skill points that correspond to one year of expected experience. */
      skillPointsPerYear: positiveIntSchema,
      /** Experience noise, uniform in [-noiseYears, +noiseYears]. */
      noiseYears: countSchema.max(10),
      maxYears: positiveIntSchema.max(50),
    }),
    askingSalary: z.strictObject({
      skillWeightBp: bpSchema,
      experienceWeightBp: bpSchema,
      experienceCapYears: positiveIntSchema.max(50),
      /** Asking salary noise, uniform in [-noiseBp, +noiseBp]. */
      noiseBp: bpSchema,
      /** Asking salaries are rounded to a multiple of this many cents. */
      roundingCents: positiveIntSchema,
    }),
    offerAcceptance: z.strictObject({
      /** A candidate accepts an effective offer down to asking salary minus this discount. */
      reservationDiscountBp: bpSchema,
      appealLiveProductBp: signedBpSchema,
      appealGrowthBp: signedBpSchema,
      /** Thirty-day MRR growth above which the growth appeal applies. */
      growthThresholdBp: signedBpSchema,
      penaltyMissedPayrollBp: bpSchema,
      penaltyInsolventBp: bpSchema,
      appealMinBp: signedBpSchema,
      appealMaxBp: signedBpSchema,
    }),
  })
  .superRefine((c, ctx) => {
    const roleIds = c.pools.map((p) => p.roleId);
    if (new Set(roleIds).size !== roleIds.length) {
      ctx.addIssue({ code: 'custom', message: 'one pool per role' });
    }
    if (c.askingSalary.skillWeightBp + c.askingSalary.experienceWeightBp !== 10_000) {
      ctx.addIssue({ code: 'custom', message: 'asking salary weights must sum to 10000 bp' });
    }
    if (c.offerAcceptance.appealMinBp > c.offerAcceptance.appealMaxBp) {
      ctx.addIssue({ code: 'custom', message: 'appealMinBp must not exceed appealMaxBp' });
    }
  });
export type CandidateGeneration = z.infer<typeof candidateGenerationSchema>;

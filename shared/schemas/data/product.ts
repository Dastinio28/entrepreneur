import { z } from 'zod';
import { INDUSTRY_IDS } from '../../constants/catalog-ids.ts';
import {
  bpSchema,
  centsSchema,
  descriptionSchema,
  nameSchema,
  positiveIntSchema,
  schemaVersionSchema,
} from './common.ts';

const curvePointSchema = z.strictObject({
  developmentPoints: z.int().min(0),
  qualityPoints: z.int().min(0).max(1000),
});

const outsourcedTierSchema = z.strictObject({
  /** Upper bound of this tier in monthly budget cents; null for the last, open-ended tier. */
  upToMonthlyBudgetCents: centsSchema.min(1).nullable(),
  /** Cost of one development point inside this tier. */
  centsPerPoint: positiveIntSchema,
});

export const saasProductSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    industryId: z.enum(INDUSTRY_IDS),
    name: nameSchema,
    description: descriptionSchema,
    maxProductsPerCompany: positiveIntSchema.max(10),
    maxQualityPoints: z.literal(1000),
    launchThresholdQualityPoints: z.int().min(1).max(1000),
    /** Share of the development-point stock lost per game month as the product ages. */
    obsolescenceMonthlyBp: bpSchema,
    minPriceCents: centsSchema.min(1),
    maxPriceCents: centsSchema.min(1),
    /** Piecewise-linear map from cumulative development points to quality points. */
    qualityCurve: z.array(curvePointSchema).min(2),
    outsourcedDevelopment: z.strictObject({
      tiers: z.array(outsourcedTierSchema).min(1),
      maxMonthlyBudgetCents: centsSchema.min(1),
    }),
  })
  .superRefine((p, ctx) => {
    if (p.minPriceCents >= p.maxPriceCents) {
      ctx.addIssue({ code: 'custom', message: 'minPriceCents must be below maxPriceCents' });
    }
    const curve = p.qualityCurve;
    if (curve[0]?.developmentPoints !== 0 || curve[0]?.qualityPoints !== 0) {
      ctx.addIssue({ code: 'custom', message: 'the quality curve must start at (0, 0)' });
    }
    if (curve[curve.length - 1]?.qualityPoints !== p.maxQualityPoints) {
      ctx.addIssue({ code: 'custom', message: 'the quality curve must end at maxQualityPoints' });
    }
    let previousSlope = Number.POSITIVE_INFINITY;
    for (let i = 1; i < curve.length; i += 1) {
      const a = curve[i - 1];
      const b = curve[i];
      if (a === undefined || b === undefined) continue;
      if (b.developmentPoints <= a.developmentPoints || b.qualityPoints <= a.qualityPoints) {
        ctx.addIssue({ code: 'custom', message: `quality curve point ${i} must increase on both axes` });
        continue;
      }
      const slope = (b.qualityPoints - a.qualityPoints) / (b.developmentPoints - a.developmentPoints);
      if (slope > previousSlope) {
        ctx.addIssue({ code: 'custom', message: `quality curve point ${i} breaks diminishing returns` });
      }
      previousSlope = slope;
    }
    const tiers = p.outsourcedDevelopment.tiers;
    tiers.forEach((tier, i) => {
      const last = i === tiers.length - 1;
      if (last !== (tier.upToMonthlyBudgetCents === null)) {
        ctx.addIssue({ code: 'custom', message: 'only the last outsourcing tier is open-ended' });
      }
      const prev = tiers[i - 1]?.upToMonthlyBudgetCents;
      if (tier.upToMonthlyBudgetCents !== null && prev !== undefined && prev !== null && tier.upToMonthlyBudgetCents <= prev) {
        ctx.addIssue({ code: 'custom', message: 'outsourcing tier bounds must increase' });
      }
    });
    if (p.launchThresholdQualityPoints > p.maxQualityPoints) {
      ctx.addIssue({ code: 'custom', message: 'launch threshold exceeds maximum quality' });
    }
  });
export type SaasProduct = z.infer<typeof saasProductSchema>;

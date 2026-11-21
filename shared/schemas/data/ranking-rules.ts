import { z } from 'zod';
import {
  bpSchema,
  centsSchema,
  idSchema,
  nameSchema,
  positiveIntSchema,
  schemaVersionSchema,
} from './common.ts';

export const RANKING_METRICS = [
  'mrr_growth',
  'operating_margin',
  'market_share',
  'innovation_index',
  'financial_management_index',
] as const;
export type RankingMetric = (typeof RANKING_METRICS)[number];

export const TIE_BREAKERS = ['overall_score', 'founder_stake_value', 'participant_id'] as const;

const weightsSchema = z
  .strictObject({
    founderStakeValueBp: bpSchema,
    profitabilityBp: bpSchema,
    growthBp: bpSchema,
    marketShareBp: bpSchema,
    stabilityBp: bpSchema,
    sustainabilityBp: bpSchema,
  })
  .refine(
    (w) =>
      w.founderStakeValueBp + w.profitabilityBp + w.growthBp + w.marketShareBp + w.stabilityBp + w.sustainabilityBp ===
      10_000,
    { message: 'ranking weights must sum to 10000 bp' },
  );

const stabilitySchema = z
  .strictObject({
    runwayFullMonths: positiveIntSchema,
    runwayWeightBp: bpSchema,
    payrollReliabilityWeightBp: bpSchema,
    solvencyWeightBp: bpSchema,
    payrollWindowMonths: positiveIntSchema,
    /** Solvency score (bp) of an insolvent company; active scores 10,000, bankrupt 0. */
    insolventSolvencyScoreBp: bpSchema,
  })
  .refine((s) => s.runwayWeightBp + s.payrollReliabilityWeightBp + s.solvencyWeightBp === 10_000, {
    message: 'stability component weights must sum to 10000 bp',
  });

const sustainabilitySchema = z
  .strictObject({
    churnWeightBp: bpSchema,
    cashFlowWeightBp: bpSchema,
    cashFlowWindowMonths: positiveIntSchema,
    /** Relative churn advantage over the segment average (bp) that earns the full churn score. */
    churnFullAdvantageBp: bpSchema.min(1),
  })
  .refine((s) => s.churnWeightBp + s.cashFlowWeightBp === 10_000, {
    message: 'sustainability component weights must sum to 10000 bp',
  });

export const rankingRulesSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    /** Top of the overall score scale. */
    scaleMax: z.literal(1000),
    averagingWindowMonths: positiveIntSchema,
    snapshotEveryDays: positiveIntSchema,
    weights: weightsSchema,
    metrics: z.strictObject({
      profitabilityWindowMonths: positiveIntSchema,
      growthWindowMonths: positiveIntSchema,
      /** MRR below which growth earns no credit (anti-exploit: tiny bases). */
      minMrrForGrowthCents: centsSchema,
      /** Trailing revenue below which the operating margin is treated as -100%. */
      minRevenueForMarginCents: centsSchema,
      stability: stabilitySchema,
      sustainability: sustainabilitySchema,
      innovation: z.strictObject({
        firstToMarketBonusPoints: z.int().min(0).max(500),
        maxFirstToMarketBonusPoints: z.int().min(0).max(1000),
      }),
    }),
    bankruptcyPlacement: z.literal('below_all_solvent'),
    tieBreakers: z.array(z.enum(TIE_BREAKERS)).min(1),
    secondaryRankings: z
      .array(z.strictObject({ id: idSchema, name: nameSchema, metric: z.enum(RANKING_METRICS) }))
      .length(RANKING_METRICS.length),
  })
  .superRefine((r, ctx) => {
    const metrics = r.secondaryRankings.map((s) => s.metric);
    if (new Set(metrics).size !== metrics.length) {
      ctx.addIssue({ code: 'custom', message: 'each ranking metric backs exactly one secondary ranking' });
    }
    const ids = r.secondaryRankings.map((s) => s.id);
    if (new Set(ids).size !== ids.length) {
      ctx.addIssue({ code: 'custom', message: 'secondary ranking ids must be unique' });
    }
    if (r.metrics.innovation.firstToMarketBonusPoints > r.metrics.innovation.maxFirstToMarketBonusPoints) {
      ctx.addIssue({ code: 'custom', message: 'first-to-market bonus exceeds its cap' });
    }
  });
export type RankingRules = z.infer<typeof rankingRulesSchema>;

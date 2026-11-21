import { z } from 'zod';
import {
  bpSchema,
  centsSchema,
  countSchema,
  positiveIntSchema,
  scoredCriteriaSchema,
  schemaVersionSchema,
  signedBpSchema,
} from './common.ts';

const calendarSchema = z
  .strictObject({
    ticksPerDay: z.literal(24),
    daysPerMonth: z.literal(30),
    monthsPerYear: z.literal(12),
    ticksPerMonth: z.literal(720),
    ticksPerYear: z.literal(8640),
    /** Hour of the day (0 to 23) at which daily processes run. */
    dailyProcessHour: z.literal(0),
  })
  .refine((c) => c.ticksPerMonth === c.ticksPerDay * c.daysPerMonth && c.ticksPerYear === c.ticksPerMonth * c.monthsPerYear, {
    message: 'calendar constants are inconsistent',
  });

const taxSchema = z.strictObject({
  lossCarryForward: z.boolean(),
  /** Share of a year's taxable profit that carried-forward losses may offset. */
  carryForwardOffsetLimitBp: bpSchema,
  /** Days between the tax accrual and the payment. */
  paymentDelayDays: countSchema,
});

const productivitySchema = z.strictObject({
  skillBaseBp: bpSchema,
  skillPerPointBp: countSchema,
  experienceBaseBp: bpSchema,
  experiencePerYearBp: countSchema,
  experienceCapYears: positiveIntSchema,
  motivationBaseBp: bpSchema,
  motivationPerPointBp: countSchema,
});

const motivationSchema = z.strictObject({
  initial: z.int().min(0).max(100),
  baseline: z.int().min(0).max(100),
  /** Salary-ratio deviation (bp) that moves the motivation target by one point. */
  salaryRatioDivisorBp: positiveIntSchema,
  salaryEffectMin: z.int().min(-100).max(0),
  salaryEffectMax: z.int().min(0).max(100),
  /** Thirty-day MRR change (bp) above which momentum counts as positive or negative. */
  momentumThresholdBp: bpSchema,
  momentumPositive: z.int().min(0).max(50),
  momentumNegative: z.int().min(-50).max(0),
  insolventPenalty: z.int().min(0).max(50),
  workloadPerExtraProduct: z.int().min(0).max(50),
  workloadMaxPenalty: z.int().min(0).max(50),
  overduePayrollTargetPenalty: z.int().min(0).max(50),
  missedPayrollImmediateHit: z.int().min(0).max(100),
  /** Share of the gap to the target that motivation closes each day. */
  dailyMoveBp: bpSchema.min(1),
  quitThreshold: z.int().min(0).max(100),
  quitAfterDays: positiveIntSchema,
});

const kpiSchema = z.strictObject({
  snapshotEveryDays: positiveIntSchema,
  burnWindowMonths: positiveIntSchema,
  runwayCapMonths: positiveIntSchema,
  growthWindowMonths: positiveIntSchema,
  marginWindowMonths: positiveIntSchema,
  /** Window over which MRR is averaged for valuation and ranking inputs. */
  mrrSmoothingDays: positiveIntSchema,
});

const valuationSchema = z
  .strictObject({
    baseMultipleMilli: positiveIntSchema,
    minMultipleMilli: positiveIntSchema,
    maxMultipleMilli: positiveIntSchema,
    /** Annualised growth (bp) is divided by this to obtain multiple milli-points. */
    growthDivisor: positiveIntSchema,
    growthTermMinMilli: z.int(),
    growthTermMaxMilli: z.int(),
    churnReferenceBp: bpSchema,
    /** Multiple milli-points gained per bp of monthly churn below the reference. */
    churnMilliPerBp: positiveIntSchema,
    churnTermMinMilli: z.int(),
    churnTermMaxMilli: z.int(),
    grossMarginReferenceBp: bpSchema,
    grossMarginDivisor: positiveIntSchema,
    grossMarginTermMinMilli: z.int(),
    grossMarginTermMaxMilli: z.int(),
    operatingMarginDivisor: positiveIntSchema,
    operatingMarginTermMinMilli: z.int(),
    operatingMarginTermMaxMilli: z.int(),
    /** Replacement-cost floor of a live product's development stock. */
    technologyFloorCentsPerDevelopmentPoint: centsSchema,
  })
  .superRefine((v, ctx) => {
    if (!(v.minMultipleMilli <= v.baseMultipleMilli && v.baseMultipleMilli <= v.maxMultipleMilli)) {
      ctx.addIssue({ code: 'custom', message: 'multiples must satisfy min <= base <= max' });
    }
    const pairs: [string, number, number][] = [
      ['growth term', v.growthTermMinMilli, v.growthTermMaxMilli],
      ['churn term', v.churnTermMinMilli, v.churnTermMaxMilli],
      ['gross margin term', v.grossMarginTermMinMilli, v.grossMarginTermMaxMilli],
      ['operating margin term', v.operatingMarginTermMinMilli, v.operatingMarginTermMaxMilli],
    ];
    for (const [label, low, high] of pairs) {
      if (low > high) ctx.addIssue({ code: 'custom', message: `${label} bounds are reversed` });
    }
  });

const loanSchema = z
  .strictObject({
    minAmountCents: centsSchema.min(1),
    minRevenueMonths: positiveIntSchema,
    maxMultipleOfMonthlyRevenue: positiveIntSchema,
    maxOpenLoansPerCompany: positiveIntSchema,
    baseRateBp: bpSchema,
    minRateBp: bpSchema,
    maxRateBp: bpSchema,
    /** Spread added to the base rate for the riskiest borrowers. */
    maxRiskSpreadBp: bpSchema,
    termTiers: z
      .array(
        z.strictObject({
          upToMultipleOfMonthlyRevenue: positiveIntSchema,
          termMonths: z.int().min(6).max(60),
        }),
      )
      .min(1),
    riskCriteria: scoredCriteriaSchema(3),
  })
  .superRefine((l, ctx) => {
    if (!(l.minRateBp <= l.maxRateBp)) {
      ctx.addIssue({ code: 'custom', message: 'minRateBp must not exceed maxRateBp' });
    }
    const last = l.termTiers[l.termTiers.length - 1];
    if (last === undefined || last.upToMultipleOfMonthlyRevenue !== l.maxMultipleOfMonthlyRevenue) {
      ctx.addIssue({ code: 'custom', message: 'the last term tier must end at maxMultipleOfMonthlyRevenue' });
    }
    for (let i = 1; i < l.termTiers.length; i += 1) {
      const a = l.termTiers[i - 1];
      const b = l.termTiers[i];
      if (a && b && (b.upToMultipleOfMonthlyRevenue <= a.upToMultipleOfMonthlyRevenue || b.termMonths <= a.termMonths)) {
        ctx.addIssue({ code: 'custom', message: 'term tiers must increase in both amount multiple and term' });
      }
    }
  });

const financingSchema = z.strictObject({
  requestCooldownDays: countSchema,
  offerValidityDays: positiveIntSchema,
  maxOpenOffersPerCompany: positiveIntSchema,
  loan: loanSchema,
});

const eventsSchema = z
  .strictObject({
    /** Chance per game day that the scheduler tries to trigger an event. */
    dailyTriggerChanceBp: bpSchema,
    maxConcurrentEvents: positiveIntSchema,
    /** Minimum days between two event triggers. */
    minGapDays: countSchema,
    /** Bounds of the combined modifier of all active events on one target. */
    modifierMinBp: signedBpSchema,
    modifierMaxBp: signedBpSchema,
  })
  .refine((e) => e.modifierMinBp < 0 && e.modifierMaxBp > 0, {
    message: 'modifier bounds must straddle zero',
  });

export const economyRulesSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  rulesetVersion: z.literal(1),
  currency: z.literal('EUR'),
  rounding: z.literal('half_even'),
  calendar: calendarSchema,
  startingCapitalCents: centsSchema.min(1),
  incorporationFeeCents: centsSchema,
  minContributionCents: centsSchema.min(1),
  founderShares: positiveIntSchema,
  employerPayrollCostsBp: bpSchema,
  recruitmentFeeMonths: countSchema,
  severanceMonths: countSchema,
  softwareToolsPerEmployeeMonthlyCents: centsSchema,
  cardFeeBp: bpSchema,
  incomeTaxRateBp: bpSchema,
  insolvencyDays: positiveIntSchema,
  bankruptcyDays: positiveIntSchema,
  homeOfficeRentMonthlyCents: centsSchema,
  tax: taxSchema,
  founder: z.strictObject({
    /** Development points (milli) the founder contributes per day, working alone. */
    devPointsPerDayMilli: countSchema,
    /** Leads per month the founder can work personally in business segments. */
    salesLeadsPerMonth: countSchema,
  }),
  hiring: z
    .strictObject({
      maxEmployeesPerCompany: positiveIntSchema,
      offerMinShareOfAskingBp: bpSchema,
      offerMaxShareOfAskingBp: z.int().min(10_000).max(100_000),
    })
    .refine((h) => h.offerMinShareOfAskingBp < h.offerMaxShareOfAskingBp, { message: 'offer bounds are reversed' }),
  marketing: z.strictObject({ maxDailyBudgetCents: centsSchema.min(1) }),
  productivity: productivitySchema,
  motivation: motivationSchema,
  kpi: kpiSchema,
  valuation: valuationSchema,
  financing: financingSchema,
  events: eventsSchema,
})
  .superRefine((r, ctx) => {
    if (r.incorporationFeeCents > r.startingCapitalCents) {
      ctx.addIssue({ code: 'custom', message: 'the incorporation fee exceeds the starting capital' });
    }
    if (r.bankruptcyDays <= r.insolvencyDays) {
      ctx.addIssue({ code: 'custom', message: 'bankruptcyDays must exceed insolvencyDays' });
    }
    if (r.motivation.salaryEffectMin > 0 || r.motivation.quitThreshold >= r.motivation.baseline) {
      ctx.addIssue({ code: 'custom', message: 'motivation thresholds are inconsistent' });
    }
  });
export type EconomyRules = z.infer<typeof economyRulesSchema>;

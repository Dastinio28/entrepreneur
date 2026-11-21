import { z } from 'zod';
import { INDUSTRY_IDS, SEGMENT_IDS } from '../../constants/catalog-ids.ts';
import {
  bpSchema,
  centsSchema,
  countSchema,
  descriptionSchema,
  nameSchema,
  positiveIntSchema,
  schemaVersionSchema,
} from './common.ts';

export const SALES_REQUIREMENTS = ['none', 'helps', 'required'] as const;
export type SalesRequirement = (typeof SALES_REQUIREMENTS)[number];

const paymentSchema = z
  .strictObject({
    /** Share of revenue paid by card at billing time. The rest is invoiced. */
    cardShareBp: bpSchema,
    /** Net payment term of invoices in days. 0 when everything is paid by card. */
    invoiceTermDays: countSchema.max(120),
    /** Share of each invoice that is never collected and written off at the due date. */
    badDebtBp: bpSchema,
  })
  .superRefine((p, ctx) => {
    if (p.cardShareBp < 10_000 && p.invoiceTermDays === 0) {
      ctx.addIssue({ code: 'custom', message: 'invoiced revenue needs a positive invoiceTermDays' });
    }
    if (p.cardShareBp === 10_000 && (p.invoiceTermDays !== 0 || p.badDebtBp !== 0)) {
      ctx.addIssue({ code: 'custom', message: 'a card-only segment has no invoice term and no bad debt' });
    }
  });

const salesSchema = z
  .strictObject({
    requirement: z.enum(SALES_REQUIREMENTS),
    /** Leads one sales manager at 100% productivity can work per month. */
    leadsPerManagerMonthly: countSchema,
    /** Conversion kept (as a share of normal) for leads that no sales capacity handled. */
    unassistedConversionBp: bpSchema,
  })
  .superRefine((s, ctx) => {
    if (s.requirement === 'none' && (s.leadsPerManagerMonthly !== 0 || s.unassistedConversionBp !== 10_000)) {
      ctx.addIssue({ code: 'custom', message: 'a segment with no sales need has no capacity and full unassisted conversion' });
    }
    if (s.requirement === 'required' && s.unassistedConversionBp !== 0) {
      ctx.addIssue({ code: 'custom', message: 'a segment that requires sales has zero unassisted conversion' });
    }
    if (s.requirement !== 'none' && s.leadsPerManagerMonthly === 0) {
      ctx.addIssue({ code: 'custom', message: 'sales-driven segments need leadsPerManagerMonthly > 0' });
    }
  });

const awarenessSchema = z.strictObject({
  /** Share of the awareness stock lost per game day. */
  decayDailyBp: bpSchema,
  /** Largest share of the remaining awareness gap one day of unlimited spend can close. */
  maxDailyGainBp: bpSchema,
  /** Daily spend (after efficiency) at which half of maxDailyGainBp is reached. */
  halfSaturationDailySpendCents: centsSchema.min(1),
  /** Word-of-mouth awareness gain per active customer per day, in milli-bp. */
  wordOfMouthMilliBpPerCustomer: countSchema,
  /** Cap of the daily word-of-mouth gain, in bp. */
  wordOfMouthCapBp: bpSchema,
});

export const segmentSchema = z.strictObject({
  id: z.enum(SEGMENT_IDS),
  name: nameSchema,
  description: descriptionSchema,
  potentialCustomers: positiveIntSchema,
  potentialGrowthAnnualBp: z.int().min(0).max(5000),
  referencePriceCents: centsSchema.min(1),
  /** Utility lost per unit of ln(price / reference price), in thousandths. */
  priceSensitivityMilli: positiveIntSchema,
  /** Quality points a product needs to meet this segment's expectation. */
  qualityExpectationPoints: z.int().min(0).max(1000),
  /** Quality expectation points gained per game month. */
  qualityExpectationDriftPerMonth: countSchema.max(50),
  /** Utility gained per 100 quality points above expectation, in thousandths. */
  qualitySlopeMilli: positiveIntSchema,
  /** Purchase probability of a fully aware prospect facing one reference product. */
  baseConversionBp: bpSchema.min(1).max(9999),
  /** Share of the not-yet-served pool that is actively shopping each game month. */
  monthlyProspectBp: bpSchema.min(1),
  monthlyChurnBp: bpSchema.min(1),
  /** Churn change per 100 quality points above (below) expectation, relative to base churn. */
  churnQualitySensitivityBp: bpSchema,
  payment: paymentSchema,
  hostingCostPerCustomerMonthlyCents: centsSchema.min(1),
  sales: salesSchema,
  awareness: awarenessSchema,
});
export type Segment = z.infer<typeof segmentSchema>;

export const saasIndustrySchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    id: z.enum(INDUSTRY_IDS),
    name: nameSchema,
    description: descriptionSchema,
    market: z.strictObject({
      /** Utility bonus for the first live product of a segment, at launch. */
      firstMoverUtilityMilli: countSchema,
      /** Days over which the first-mover bonus fades linearly to zero. */
      firstMoverDurationDays: positiveIntSchema,
    }),
    segments: z.array(segmentSchema).length(SEGMENT_IDS.length),
  })
  .superRefine((industry, ctx) => {
    const ids = industry.segments.map((s) => s.id);
    if (new Set(ids).size !== ids.length) {
      ctx.addIssue({ code: 'custom', message: 'segment ids must be unique' });
    }
  });
export type SaasIndustry = z.infer<typeof saasIndustrySchema>;

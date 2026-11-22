import { z } from 'zod';
import { schemaVersionSchema } from './common.ts';

const int = z.int();
const nonNeg = z.int().min(0);
const hourRange = z.tuple([z.int().min(0).max(23), z.int().min(1).max(24)]);

/** Social economy parameters (ECONOMY_RULES 33): relations, reputation, partnerships, loans, hostile actions. */
export const socialRulesSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  _note: z.string().optional(),
  tiers: z
    .strictObject({ enemyMax: int, rivalMax: int, acquaintanceMin: int, friendMin: int, allyMin: int })
    .refine(
      (t) => -100 <= t.enemyMax && t.enemyMax < t.rivalMax && t.rivalMax < 0 && 0 < t.acquaintanceMin && t.acquaintanceMin < t.friendMin && t.friendMin < t.allyMin && t.allyMin <= 100,
      { message: 'tier thresholds must be ordered' },
    ),
  reputation: z.strictObject({
    start: z.int().min(0).max(100),
    insultActor: int,
    complimentTarget: int,
    declareRivalry: int,
    loanDefault: int,
    loanRepaid: int,
    partnershipCompleted: int,
    poachActor: int,
    smearMax: nonNeg,
    smearPerBudgetCents: z.int().min(1),
  }),
  interact: z.strictObject({
    talk: z.strictObject({ delta: int, cafeDelta: int, plazaDelta: int, cooldownHours: nonNeg }),
    compliment: z.strictObject({ delta: int, cooldownHours: nonNeg }),
    insult: z.strictObject({ delta: int, cooldownHours: nonNeg, targetMental: int }),
    networkingBonus: nonNeg,
    networkingHours: z.array(hourRange),
    friendTimeMentalPerHour: nonNeg,
  }),
  friendRequest: z.strictObject({ minScore: int, acceptedScore: int, expiresDays: z.int().min(1) }),
  rivalry: z.strictObject({ scoreCap: int }),
  peace: z.strictObject({ expiresDays: z.int().min(1) }),
  partnership: z.strictObject({
    minDays: z.int().min(1),
    maxDays: z.int().min(1),
    maxActivePerCompany: z.int().min(1),
    coMarketing: z.strictObject({ minBudgetCents: z.int().min(2), maxBudgetCents: z.int().min(2) }),
    referral: z.strictObject({ shareBp: z.int().min(0).max(10_000) }),
    proposalExpiresDays: z.int().min(1),
    relationOnAccept: int,
  }),
  founderLoan: z.strictObject({
    minCents: z.int().min(1),
    maxCents: z.int().min(1),
    maxRateBp: nonNeg,
    minTermDays: z.int().min(1),
    maxTermDays: z.int().min(1),
    offerExpiresDays: z.int().min(1),
    defaultRelation: int,
    repaidRelation: int,
  }),
  poach: z.strictObject({
    recruiterFeeBp: nonNeg,
    baseChanceBp: nonNeg,
    chancePerUpliftPctBp: nonNeg,
    motivationChanceBp: nonNeg,
    retentionPerSalaryBp: nonNeg,
    minChanceBp: nonNeg,
    maxChanceBp: z.int().min(0).max(10_000),
    resolveHours: z.int().min(1),
    relationSuccess: int,
    relationFailure: int,
  }),
  smear: z.strictObject({
    minBudgetCents: z.int().min(1),
    maxBudgetCents: z.int().min(1),
    days: z.int().min(1),
    awarenessBpPerBudgetCents: z.int().min(1),
    maxDailyAwarenessBp: z.int().min(0).max(10_000),
    prMaxReductionBp: z.int().min(0).max(10_000),
    relation: int,
  }),
  priceWar: z.strictObject({ days: z.int().min(1), churnSensitivityBp: nonNeg, priceSensitivityBp: nonNeg, relation: int }),
  feedKept: z.int().min(1).max(500),
});
export type SocialRulesData = z.infer<typeof socialRulesSchema>;

/** Chat word filter (MULTIPLAYER 14). */
export const chatFilterSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  _note: z.string().optional(),
  words: z.array(z.string().regex(/^[a-z]{2,30}$/)).min(1),
});
export type ChatFilterData = z.infer<typeof chatFilterSchema>;

import { z } from 'zod';
import { schemaVersionSchema } from './common.ts';

/** Founder activities derived by the server (MULTIPLAYER 13, ECONOMY_RULES 32). */
export const FOUNDER_ACTIVITIES = ['sleeping', 'working', 'gym', 'park', 'cafe', 'socialising', 'commuting', 'idle', 'burnout'] as const;
export type FounderActivityId = (typeof FOUNDER_ACTIVITIES)[number];

const delta = z.int().min(-50).max(50);
const needDelta = z.strictObject({ energy: delta, physical: delta, mental: delta });
const need = z.int().min(0).max(100);

export const founderNeedsSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  _note: z.string().optional(),
  start: z.strictObject({ energy: need, physical: need, mental: need }),
  activities: z.strictObject({
    sleeping: needDelta,
    working: needDelta,
    gym: needDelta,
    park: needDelta,
    cafe: needDelta,
    socialising: needDelta,
    commuting: needDelta,
    idle: needDelta,
    burnout: needDelta,
  }),
  awakeAtNight: needDelta,
  productivity: z.strictObject({
    weights: z
      .strictObject({ energy: z.int().min(0), physical: z.int().min(0), mental: z.int().min(0) })
      .refine((w) => w.energy + w.physical + w.mental === 100, { message: 'weights must sum to 100' }),
    fullAtWeightedNeed: z.int().min(1).max(100),
    minMultiplierBp: z.int().min(0).max(10_000),
    referenceWorkHours: z.int().min(1).max(24),
    maxEffectiveWorkHoursPerDay: z.int().min(1).max(24),
  }),
  burnout: z.strictObject({ lowEnergyThreshold: need, lowEnergyHours: z.int().min(1).max(240), restDays: z.int().min(1).max(30) }),
  meetClients: z.strictObject({ energyHours: z.int().min(0).max(12), salesManagerEquivalentBp: z.int().min(0).max(100_000) }),
  founderSales: z.strictObject({ salesManagerEquivalentBp: z.int().min(0).max(100_000) }),
});
export type FounderNeedsData = z.infer<typeof founderNeedsSchema>;

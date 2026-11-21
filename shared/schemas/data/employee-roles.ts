import { z } from 'zod';
import { ROLE_IDS } from '../../constants/catalog-ids.ts';
import {
  bpSchema,
  centsSchema,
  descriptionSchema,
  nameSchema,
  positiveIntSchema,
  schemaVersionSchema,
} from './common.ts';

export const OUTPUT_KINDS = ['development_points', 'sales_capacity', 'marketing_efficiency'] as const;
export type OutputKind = (typeof OUTPUT_KINDS)[number];

/** What one unit of a role's productivity produces. */
export const outputModelSchema = z.discriminatedUnion('kind', [
  z.strictObject({
    kind: z.literal('development_points'),
    /** Development points, in milli-points, produced per working day at 100% productivity. */
    basePointsPerDayMilli: positiveIntSchema,
  }),
  z.strictObject({
    kind: z.literal('sales_capacity'),
    /** Close-rate multiplier at zero productivity. */
    closeRateBaseBp: bpSchema,
    /** Close-rate multiplier added at 100% productivity. */
    closeRateProductivityShareBp: bpSchema,
  }),
  z.strictObject({
    kind: z.literal('marketing_efficiency'),
    /** Largest efficiency boost the whole marketing team can ever add. */
    maxBoostBp: positiveIntSchema,
    /** Summed team productivity (bp) at which half of the maximum boost is reached. */
    halfBoostProductivityBp: positiveIntSchema,
  }),
]);

export const roleSchema = z
  .strictObject({
    id: z.enum(ROLE_IDS),
    name: nameSchema,
    description: descriptionSchema,
    salaryMonthlyMinCents: centsSchema.min(1),
    salaryMonthlyMaxCents: centsSchema.min(1),
    outputModel: outputModelSchema,
  })
  .refine((r) => r.salaryMonthlyMinCents < r.salaryMonthlyMaxCents, {
    message: 'salaryMonthlyMinCents must be below salaryMonthlyMaxCents',
  });
export type Role = z.infer<typeof roleSchema>;

export const employeeRolesSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  roles: z.array(roleSchema).length(ROLE_IDS.length),
});
export type EmployeeRoles = z.infer<typeof employeeRolesSchema>;

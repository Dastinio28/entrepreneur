import { z } from 'zod';
import { descriptionSchema, schemaVersionSchema } from './common.ts';

const nameListSchema = z
  .array(z.string().trim().min(2).max(24))
  .min(60)
  .superRefine((names, ctx) => {
    if (new Set(names).size !== names.length) {
      ctx.addIssue({ code: 'custom', message: 'names must be unique within a list' });
    }
  });

export const employeeNamesSchema = z.strictObject({
  schemaVersion: schemaVersionSchema,
  description: descriptionSchema,
  firstNames: nameListSchema,
  lastNames: nameListSchema,
});
export type EmployeeNames = z.infer<typeof employeeNamesSchema>;

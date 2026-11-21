import { z } from 'zod';
import { descriptionSchema, idSchema, schemaVersionSchema } from './common.ts';

export const aiCompanySchema = z.strictObject({
  id: idSchema,
  companyName: z.string().trim().min(2).max(40),
  founderName: z.string().trim().min(3).max(40),
  tagline: z.string().trim().min(10).max(100),
});
export type AiCompany = z.infer<typeof aiCompanySchema>;

export const aiCompaniesSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    description: descriptionSchema,
    companies: z.array(aiCompanySchema).min(16),
  })
  .superRefine((file, ctx) => {
    for (const key of ['id', 'companyName', 'founderName'] as const) {
      const values = file.companies.map((c) => c[key]);
      if (new Set(values).size !== values.length) {
        ctx.addIssue({ code: 'custom', message: `${key} values must be unique` });
      }
    }
  });
export type AiCompanies = z.infer<typeof aiCompaniesSchema>;

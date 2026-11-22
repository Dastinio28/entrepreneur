import type { z } from 'zod';
import { AI_PROFILE_IDS } from '../../constants/catalog-ids.ts';
import { aiCompaniesSchema } from './ai-companies.ts';
import { aiProfileSchema } from './ai-profile.ts';
import { candidateGenerationSchema } from './candidate-generation.ts';
import { cityLayoutSchema } from './city-layout.ts';
import { economyRulesSchema } from './economy-rules.ts';
import { employeeNamesSchema } from './employee-names.ts';
import { employeeRolesSchema } from './employee-roles.ts';
import { eventCatalogSchema } from './event-catalog.ts';
import { founderNeedsSchema } from './founder-needs.ts';
import { saasIndustrySchema } from './industry.ts';
import { investorArchetypesSchema } from './investor-archetypes.ts';
import { saasProductSchema } from './product.ts';
import { rankingRulesSchema } from './ranking-rules.ts';
import { seasonPresetsSchema } from './season-presets.ts';
import { chatFilterSchema, socialRulesSchema } from './social-rules.ts';

export * from './ai-companies.ts';
export * from './ai-profile.ts';
export * from './candidate-generation.ts';
export * from './city-layout.ts';
export * from './common.ts';
export * from './economy-rules.ts';
export * from './employee-names.ts';
export * from './employee-roles.ts';
export * from './event-catalog.ts';
export * from './founder-needs.ts';
export * from './industry.ts';
export * from './investor-archetypes.ts';
export * from './product.ts';
export * from './ranking-rules.ts';
export * from './season-presets.ts';
export * from './social-rules.ts';

export interface DataFileEntry {
  /** Path relative to the repository root, with forward slashes. */
  readonly path: string;
  readonly schema: z.ZodType;
}

/**
 * Every JSON file under data/ and shared/rules/, mapped to the schema that validates it.
 * A JSON file missing from this list is an error caught by tests/simulation/data-files.test.ts.
 */
export const DATA_FILE_SCHEMAS: readonly DataFileEntry[] = [
  { path: 'data/industries/saas.json', schema: saasIndustrySchema },
  { path: 'data/products/saas_product.json', schema: saasProductSchema },
  { path: 'data/employees/roles.json', schema: employeeRolesSchema },
  { path: 'data/employees/candidate_generation.json', schema: candidateGenerationSchema },
  { path: 'data/employees/names.json', schema: employeeNamesSchema },
  { path: 'data/events/events.json', schema: eventCatalogSchema },
  { path: 'data/competitors/ai_companies.json', schema: aiCompaniesSchema },
  ...AI_PROFILE_IDS.map((id): DataFileEntry => ({ path: `data/ai_profiles/${id}.json`, schema: aiProfileSchema })),
  { path: 'data/investors/archetypes.json', schema: investorArchetypesSchema },
  { path: 'data/world/city_layout.json', schema: cityLayoutSchema },
  { path: 'data/world/founder_needs.json', schema: founderNeedsSchema },
  { path: 'data/world/social_rules.json', schema: socialRulesSchema },
  { path: 'data/world/chat_filter.json', schema: chatFilterSchema },
  { path: 'shared/rules/economy.json', schema: economyRulesSchema },
  { path: 'shared/rules/season_presets.json', schema: seasonPresetsSchema },
  { path: 'shared/rules/ranking.json', schema: rankingRulesSchema },
];

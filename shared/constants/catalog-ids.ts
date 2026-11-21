/**
 * Stable identifiers of catalog content defined in data/ and shared/rules/.
 * Ids are snake_case strings; display names live in the data files (English only).
 */

export const INDUSTRY_IDS = ['saas'] as const;
export type IndustryId = (typeof INDUSTRY_IDS)[number];

export const SEGMENT_IDS = ['freelancers', 'small_business', 'medium_business'] as const;
export type SegmentId = (typeof SEGMENT_IDS)[number];

export const ROLE_IDS = ['developer', 'sales_manager', 'marketing_specialist'] as const;
export type RoleId = (typeof ROLE_IDS)[number];

export const AI_PROFILE_IDS = [
  'growth_hacker',
  'financial_manager',
  'innovator',
  'aggressive_competitor',
  'strategic_entrepreneur',
] as const;
export type AiProfileId = (typeof AI_PROFILE_IDS)[number];

export const INVESTOR_ARCHETYPE_IDS = ['business_angel', 'seed_fund', 'growth_fund'] as const;
export type InvestorArchetypeId = (typeof INVESTOR_ARCHETYPE_IDS)[number];

export const SEASON_PRESET_IDS = ['standard', 'blitz', 'test'] as const;
export type SeasonPresetId = (typeof SEASON_PRESET_IDS)[number];

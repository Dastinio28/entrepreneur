import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  AI_PROFILE_IDS,
  INVESTOR_ARCHETYPE_IDS,
  ROLE_IDS,
  SEASON_PRESET_IDS,
  SEGMENT_IDS,
} from '../../shared/constants/catalog-ids.ts';
import {
  DATA_FILE_SCHEMAS,
  EVENT_EFFECT_TARGETS,
  SEGMENT_SCOPED_EFFECT_TARGETS,
  aiCompaniesSchema,
  aiProfileSchema,
  candidateGenerationSchema,
  economyRulesSchema,
  employeeNamesSchema,
  employeeRolesSchema,
  eventCatalogSchema,
  investorArchetypesSchema,
  rankingRulesSchema,
  saasIndustrySchema,
  saasProductSchema,
  seasonPresetsSchema,
} from '../../shared/schemas/data/index.ts';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

function readJson(path: string): unknown {
  return JSON.parse(readFileSync(join(ROOT, path), 'utf8'));
}

function walkJson(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) out.push(...walkJson(full));
    else if (entry.endsWith('.json')) out.push(relative(ROOT, full).split(sep).join('/'));
  }
  return out;
}

/** Every string value in a JSON tree, with its key path, to scan for non-English content. */
function collectStrings(value: unknown, path = ''): { path: string; text: string }[] {
  if (typeof value === 'string') return [{ path, text: value }];
  if (Array.isArray(value)) return value.flatMap((v, i) => collectStrings(v, `${path}[${i}]`));
  if (value !== null && typeof value === 'object') {
    return Object.entries(value).flatMap(([k, v]) => collectStrings(v, path === '' ? k : `${path}.${k}`));
  }
  return [];
}

describe('data and rules files: schema validation', () => {
  it('lists every file once', () => {
    const paths = DATA_FILE_SCHEMAS.map((e) => e.path);
    expect(new Set(paths).size).toBe(paths.length);
  });

  for (const entry of DATA_FILE_SCHEMAS) {
    it(`${entry.path} matches its schema`, () => {
      const result = entry.schema.safeParse(readJson(entry.path));
      expect(result.success, result.success ? '' : JSON.stringify(result.error.issues, null, 2)).toBe(true);
    });
  }

  it('has no orphan JSON file under data/ or shared/rules/', () => {
    const onDisk = [...walkJson(join(ROOT, 'data')), ...walkJson(join(ROOT, 'shared', 'rules'))]
      // The client-only city layout (data/world/) is validated by the Godot client tests.
      .filter((p) => !p.startsWith('data/world/'))
      .sort();
    const listed = DATA_FILE_SCHEMAS.map((e) => e.path).sort();
    expect(onDisk).toEqual(listed);
  });

  it('keeps data and rules files English-only (ASCII text)', () => {
    // The city layout is shared with the client UI and may spell English loanwords with accents ("Café").
    const accentsAllowed = new Set(['data/world/city_layout.json']);
    for (const entry of DATA_FILE_SCHEMAS) {
      const pattern = accentsAllowed.has(entry.path) ? /^[\x20-\x7EÀ-ÿ]*$/ : /^[\x20-\x7E]*$/;
      for (const { path, text } of collectStrings(readJson(entry.path))) {
        expect(pattern.test(text), `${entry.path} ${path} contains non-ASCII text`).toBe(true);
      }
    }
  });
});

describe('cross-file checks', () => {
  it('defines exactly the catalog segments, in order', () => {
    const industry = saasIndustrySchema.parse(readJson('data/industries/saas.json'));
    expect(industry.segments.map((s) => s.id)).toEqual([...SEGMENT_IDS]);
  });

  it('keeps segment parameters ordered as the design brief states', () => {
    const [freelancers, small, medium] = saasIndustrySchema.parse(readJson('data/industries/saas.json')).segments;
    if (!freelancers || !small || !medium) throw new Error('segments missing');
    expect(freelancers.potentialCustomers).toBeGreaterThan(small.potentialCustomers);
    expect(small.potentialCustomers).toBeGreaterThan(medium.potentialCustomers);
    expect(freelancers.referencePriceCents).toBeLessThan(small.referencePriceCents);
    expect(small.referencePriceCents).toBeLessThan(medium.referencePriceCents);
    expect(freelancers.priceSensitivityMilli).toBeGreaterThan(small.priceSensitivityMilli);
    expect(small.priceSensitivityMilli).toBeGreaterThan(medium.priceSensitivityMilli);
    expect(freelancers.baseConversionBp).toBeGreaterThan(small.baseConversionBp);
    expect(small.baseConversionBp).toBeGreaterThan(medium.baseConversionBp);
    expect(freelancers.monthlyChurnBp).toBeGreaterThan(small.monthlyChurnBp);
    expect(small.monthlyChurnBp).toBeGreaterThan(medium.monthlyChurnBp);
    expect(freelancers.payment.cardShareBp).toBe(10_000);
    expect(small.payment.cardShareBp).toBe(6000);
    expect(small.payment.invoiceTermDays).toBe(30);
    expect(medium.payment.cardShareBp).toBe(0);
    expect(medium.payment.invoiceTermDays).toBe(45);
    expect(medium.sales.requirement).toBe('required');
    expect([
      freelancers.hostingCostPerCustomerMonthlyCents,
      small.hostingCostPerCustomerMonthlyCents,
      medium.hostingCostPerCustomerMonthlyCents,
    ]).toEqual([60, 250, 1800]);
  });

  it('defines exactly the catalog roles with ordered salary ranges', () => {
    const { roles } = employeeRolesSchema.parse(readJson('data/employees/roles.json'));
    expect(roles.map((r) => r.id)).toEqual([...ROLE_IDS]);
    for (const role of roles) {
      expect(role.salaryMonthlyMinCents).toBeLessThan(role.salaryMonthlyMaxCents);
    }
  });

  it('generates candidates for every role', () => {
    const generation = candidateGenerationSchema.parse(readJson('data/employees/candidate_generation.json'));
    expect(generation.pools.map((p) => p.roleId).sort()).toEqual([...ROLE_IDS].sort());
    expect(generation.availabilityDays.min).toBeLessThanOrEqual(generation.availabilityDays.max);
  });

  it('has unique first and last names', () => {
    const names = employeeNamesSchema.parse(readJson('data/employees/names.json'));
    expect(names.firstNames.length).toBeGreaterThanOrEqual(60);
    expect(names.lastNames.length).toBeGreaterThanOrEqual(60);
    expect(new Set(names.firstNames).size).toBe(names.firstNames.length);
    expect(new Set(names.lastNames).size).toBe(names.lastNames.length);
  });

  it('has one AI profile file per catalog id, with weights summing to 10000', () => {
    for (const id of AI_PROFILE_IDS) {
      const profile = aiProfileSchema.parse(readJson(`data/ai_profiles/${id}.json`));
      expect(profile.id).toBe(id);
      const w = profile.weights;
      expect(w.growth + w.profitability + w.quality + w.marketShare + w.cashSafety).toBe(10_000);
    }
    const profileFiles = DATA_FILE_SCHEMAS.filter((e) => e.path.startsWith('data/ai_profiles/'));
    expect(profileFiles).toHaveLength(AI_PROFILE_IDS.length);
  });

  it('gives AI profiles distinct behaviour', () => {
    const profiles = AI_PROFILE_IDS.map((id) => aiProfileSchema.parse(readJson(`data/ai_profiles/${id}.json`)));
    const stances = profiles.map((p) => p.pricingStanceBp);
    expect(new Set(stances).size).toBe(profiles.length);
    const reviewHours = profiles.map((p) => p.dailyReviewHour);
    expect(new Set(reviewHours).size).toBe(profiles.length);
  });

  it('has fictional AI companies with unique names', () => {
    const { companies } = aiCompaniesSchema.parse(readJson('data/competitors/ai_companies.json'));
    expect(companies.length).toBeGreaterThanOrEqual(16);
    expect(new Set(companies.map((c) => c.companyName)).size).toBe(companies.length);
  });

  it('defines every investor archetype with weights summing to 10000', () => {
    const { archetypes } = investorArchetypesSchema.parse(readJson('data/investors/archetypes.json'));
    expect(archetypes.map((a) => a.id)).toEqual([...INVESTOR_ARCHETYPE_IDS]);
    for (const a of archetypes) {
      expect(a.criteria.reduce((s, c) => s + c.weightBp, 0)).toBe(10_000);
    }
    const [angel, seed, growth] = archetypes;
    if (!angel || !seed || !growth) throw new Error('archetypes missing');
    expect(angel.amountMaxCents).toBeLessThan(seed.amountMinCents);
    expect(seed.amountMaxCents).toBeLessThan(growth.amountMinCents);
    expect(seed.requirements.minMrrCents).toBe(500_000);
    expect(growth.requirements.minMrrCents).toBe(5_000_000);
  });

  it('uses valid, coherent event definitions', () => {
    const { events } = eventCatalogSchema.parse(readJson('data/events/events.json'));
    const targets = new Set<string>(EVENT_EFFECT_TARGETS);
    for (const event of events) {
      for (const effect of event.effects) expect(targets.has(effect.target)).toBe(true);
      if (event.scope !== 'global') {
        for (const effect of event.effects) {
          expect(SEGMENT_SCOPED_EFFECT_TARGETS).toContain(effect.target);
        }
      }
      expect(event.durationDays.min).toBeLessThanOrEqual(event.durationDays.max);
    }
    const categories = new Set(events.map((e) => e.category));
    for (const required of ['demand', 'costs', 'technology', 'economy', 'opportunity', 'regulation', 'consumer', 'interest_rates']) {
      expect([...categories], `missing event category ${required}`).toContain(required);
    }
  });

  it('keeps ranking weights summing to 10000 and uses a 3-month window', () => {
    const ranking = rankingRulesSchema.parse(readJson('shared/rules/ranking.json'));
    const w = ranking.weights;
    expect(
      w.founderStakeValueBp + w.profitabilityBp + w.growthBp + w.marketShareBp + w.stabilityBp + w.sustainabilityBp,
    ).toBe(10_000);
    expect(ranking.averagingWindowMonths).toBe(3);
    expect(ranking.secondaryRankings).toHaveLength(5);
  });

  it('matches the economy defaults of the design brief', () => {
    const rules = economyRulesSchema.parse(readJson('shared/rules/economy.json'));
    expect(rules.rulesetVersion).toBe(1);
    expect(rules.startingCapitalCents).toBe(1_000_000);
    expect(rules.incorporationFeeCents).toBe(25_000);
    expect(rules.minContributionCents).toBe(100);
    expect(rules.founderShares).toBe(1_000_000);
    expect(rules.employerPayrollCostsBp).toBe(3000);
    expect(rules.recruitmentFeeMonths).toBe(1);
    expect(rules.severanceMonths).toBe(1);
    expect(rules.softwareToolsPerEmployeeMonthlyCents).toBe(8000);
    expect(rules.cardFeeBp).toBe(290);
    expect(rules.incomeTaxRateBp).toBe(2500);
    expect(rules.insolvencyDays).toBe(30);
    expect(rules.bankruptcyDays).toBe(60);
    expect(rules.rounding).toBe('half_even');
    expect(rules.financing.loan.maxMultipleOfMonthlyRevenue).toBe(6);
    expect(rules.financing.loan.minRevenueMonths).toBe(3);
  });

  it('defines the three season presets with consistent real durations', () => {
    const { presets } = seasonPresetsSchema.parse(readJson('shared/rules/season_presets.json'));
    expect(presets.map((p) => p.id)).toEqual([...SEASON_PRESET_IDS]);
    const rules = economyRulesSchema.parse(readJson('shared/rules/economy.json'));
    const ticks = (months: number): number => months * rules.calendar.ticksPerMonth;
    const byId = new Map(presets.map((p) => [p.id, p]));
    const standard = byId.get('standard');
    const blitz = byId.get('blitz');
    const testPreset = byId.get('test');
    // Round 4: one game day = 5 real minutes, a 24-month season = 60 real hours.
    expect(standard?.msPerTick).toBe(12_500);
    expect(blitz?.msPerTick).toBe(5000);
    expect(testPreset?.msPerTick).toBeNull();
    const dayMs = 24 * 60 * 60 * 1000;
    expect((ticks(24) * 12_500) / (60 * 60 * 1000)).toBe(60);
    expect((ticks(24) * 5000) / dayMs).toBe(1);
    for (const p of presets) {
      expect(p.durationMonths).toBe(24);
      expect(p.maxParticipants).toBe(8);
    }
  });

  it('keeps the product model consistent with segment expectations', () => {
    const product = saasProductSchema.parse(readJson('data/products/saas_product.json'));
    const industry = saasIndustrySchema.parse(readJson('data/industries/saas.json'));
    for (const segment of industry.segments) {
      expect(segment.qualityExpectationPoints).toBeLessThanOrEqual(product.maxQualityPoints);
    }
    expect(product.launchThresholdQualityPoints).toBeLessThan(
      Math.min(...industry.segments.map((s) => s.qualityExpectationPoints)),
    );
    const maxPrice = Math.max(...industry.segments.map((s) => s.referencePriceCents));
    expect(product.maxPriceCents).toBeGreaterThan(maxPrice);
  });
});

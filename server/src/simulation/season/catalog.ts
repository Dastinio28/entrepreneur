/**
 * Read-only game data used by the season engine, loaded once from data/ and shared/rules/.
 * Only the fields the engine needs are typed here; the zod schemas in shared/schemas/data
 * validate the files themselves (tests/simulation/data-files.test.ts).
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { AiProfileId, RoleId, SegmentId } from '../../../../shared/constants/catalog-ids.ts';

const ROOT = join(import.meta.dirname, '..', '..', '..', '..');

function readJson<T>(relativePath: string): T {
  return JSON.parse(readFileSync(join(ROOT, relativePath), 'utf8')) as T;
}

export interface SegmentData {
  readonly id: SegmentId;
  readonly name: string;
  readonly potentialCustomers: number;
  readonly potentialGrowthAnnualBp: number;
  readonly referencePriceCents: number;
  readonly priceSensitivityMilli: number;
  readonly qualityExpectationPoints: number;
  readonly qualityExpectationDriftPerMonth: number;
  readonly qualitySlopeMilli: number;
  readonly baseConversionBp: number;
  readonly monthlyProspectBp: number;
  readonly monthlyChurnBp: number;
  readonly churnQualitySensitivityBp: number;
  readonly payment: { readonly cardShareBp: number; readonly invoiceTermDays: number; readonly badDebtBp: number };
  readonly hostingCostPerCustomerMonthlyCents: number;
  readonly sales: {
    readonly requirement: 'none' | 'helps' | 'required';
    readonly leadsPerManagerMonthly: number;
    readonly unassistedConversionBp: number;
  };
  readonly awareness: {
    readonly decayDailyBp: number;
    readonly maxDailyGainBp: number;
    readonly halfSaturationDailySpendCents: number;
    readonly wordOfMouthMilliBpPerCustomer: number;
    readonly wordOfMouthCapBp: number;
  };
}

export interface RoleData {
  readonly id: RoleId;
  readonly name: string;
  readonly salaryMonthlyMinCents: number;
  readonly salaryMonthlyMaxCents: number;
}

export interface AiProfileData {
  readonly id: AiProfileId;
  readonly displayName: string;
  readonly minRunwayMonths: number;
  readonly maxMarketingShareOfRevenueBp: number;
  readonly pricingStanceBp: number;
  readonly rdShareBp: number;
  readonly hiringAggressiveness: number;
  readonly riskTolerance: number;
  readonly adaptivity: number;
  readonly financingAppetite: number;
}

export interface AiCompanyIdentity {
  readonly id: string;
  readonly companyName: string;
  readonly founderName: string;
  readonly tagline: string;
}

export interface ProductRules {
  readonly maxProductsPerCompany: number;
  readonly launchThresholdQualityPoints: number;
  readonly obsolescenceMonthlyBp: number;
  readonly minPriceCents: number;
  readonly maxPriceCents: number;
  readonly qualityCurve: readonly { readonly developmentPoints: number; readonly qualityPoints: number }[];
  readonly outsourcedDevelopment: {
    readonly tiers: readonly { readonly upToMonthlyBudgetCents: number | null; readonly centsPerPoint: number }[];
    readonly maxMonthlyBudgetCents: number;
  };
}

export interface EventData {
  readonly id: string;
  readonly name: string;
  readonly description?: string;
}

export interface Catalog {
  readonly segments: readonly SegmentData[];
  readonly firstMoverUtilityMilli: number;
  readonly firstMoverDurationDays: number;
  readonly roles: readonly RoleData[];
  readonly aiProfiles: readonly AiProfileData[];
  readonly aiCompanies: readonly AiCompanyIdentity[];
  readonly product: ProductRules;
  readonly employeeNames: { readonly firstNames: readonly string[]; readonly lastNames: readonly string[] };
}

let cached: Catalog | undefined;

export function catalog(): Catalog {
  if (cached !== undefined) return cached;
  const saas = readJson<{ market: { firstMoverUtilityMilli: number; firstMoverDurationDays: number }; segments: SegmentData[] }>(
    'data/industries/saas.json',
  );
  const profileIds: AiProfileId[] = [
    'growth_hacker',
    'financial_manager',
    'innovator',
    'aggressive_competitor',
    'strategic_entrepreneur',
  ];
  cached = {
    segments: saas.segments,
    firstMoverUtilityMilli: saas.market.firstMoverUtilityMilli,
    firstMoverDurationDays: saas.market.firstMoverDurationDays,
    roles: readJson<{ roles: RoleData[] }>('data/employees/roles.json').roles,
    aiProfiles: profileIds.map((id) => readJson<AiProfileData>(`data/ai_profiles/${id}.json`)),
    aiCompanies: readJson<{ companies: AiCompanyIdentity[] }>('data/competitors/ai_companies.json').companies,
    product: readJson<ProductRules>('data/products/saas_product.json'),
    employeeNames: readJson<{ firstNames: string[]; lastNames: string[] }>('data/employees/names.json'),
  };
  return cached;
}

export function segmentData(id: SegmentId): SegmentData {
  const found = catalog().segments.find((s) => s.id === id);
  if (found === undefined) throw new Error(`Unknown segment ${id}`);
  return found;
}

export function roleData(id: RoleId): RoleData {
  const found = catalog().roles.find((r) => r.id === id);
  if (found === undefined) throw new Error(`Unknown role ${id}`);
  return found;
}

export function aiProfile(id: AiProfileId): AiProfileData {
  const found = catalog().aiProfiles.find((p) => p.id === id);
  if (found === undefined) throw new Error(`Unknown AI profile ${id}`);
  return found;
}

/** Piecewise-linear quality curve (ECONOMY_RULES 12.4); `points` are whole development points. */
export function qualityFromPoints(points: number): number {
  const curve = catalog().product.qualityCurve;
  for (let i = 1; i < curve.length; i++) {
    const a = curve[i - 1]!;
    const b = curve[i]!;
    if (points < b.developmentPoints) {
      return a.qualityPoints + Math.floor(((points - a.developmentPoints) * (b.qualityPoints - a.qualityPoints)) / (b.developmentPoints - a.developmentPoints));
    }
  }
  return curve[curve.length - 1]!.qualityPoints;
}

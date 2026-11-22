/**
 * The rule limits the UI displays, read from the same constants and data files the command handlers
 * enforce, so the client never hard-codes a limit (contract: view `rules`).
 */
import { ROLE_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { catalog } from './catalog.ts';
import { salaryBand } from './people.ts';
import { BANKRUPTCY_DAYS, INSOLVENCY_WARNING_DAYS, MAX_EMPLOYEES, MAX_MARKETING_DAILY_CENTS, MAX_PENDING_OFFERS, OFFER_RESOLUTION_DAYS, RESERVATION_BP } from './rules.ts';
import { OFFER_VALIDITY_DAYS } from './financing.ts';

export interface PublicRules {
  readonly maxProductsPerCompany: number;
  readonly minPriceCents: number;
  readonly maxPriceCents: number;
  readonly maxDailyMarketingCents: number;
  readonly maxOutsourcedMonthlyCents: number;
  readonly salaryRanges: Readonly<Record<string, { readonly minCents: number; readonly maxCents: number }>>;
  readonly bankruptcy: { readonly insolvencyGraceDays: number; readonly insolvencyWarningDays: number };
  readonly hiring: { readonly offerResolutionDays: number; readonly maxEmployees: number; readonly maxPendingOffers: number; readonly reservationBp: number };
  readonly financing: { readonly offerValidityDays: number };
}

export function publicRules(): PublicRules {
  const product = catalog().product;
  const salaryRanges: Record<string, { minCents: number; maxCents: number }> = {};
  for (const role of ROLE_IDS) {
    const band = salaryBand(role);
    salaryRanges[role] = { minCents: band.min, maxCents: band.max };
  }
  return {
    maxProductsPerCompany: product.maxProductsPerCompany,
    minPriceCents: product.minPriceCents,
    maxPriceCents: product.maxPriceCents,
    maxDailyMarketingCents: MAX_MARKETING_DAILY_CENTS,
    maxOutsourcedMonthlyCents: product.outsourcedDevelopment.maxMonthlyBudgetCents,
    salaryRanges,
    bankruptcy: { insolvencyGraceDays: BANKRUPTCY_DAYS, insolvencyWarningDays: INSOLVENCY_WARNING_DAYS },
    hiring: { offerResolutionDays: OFFER_RESOLUTION_DAYS, maxEmployees: MAX_EMPLOYEES, maxPendingOffers: MAX_PENDING_OFFERS, reservationBp: RESERVATION_BP },
    financing: { offerValidityDays: OFFER_VALIDITY_DAYS },
  };
}

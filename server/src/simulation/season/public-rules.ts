/**
 * The rule limits the UI displays, read from the same constants and data files the command handlers
 * enforce, so the client never hard-codes a limit (contract: view `rules`).
 */
import { ROLE_IDS } from '../../../../shared/constants/catalog-ids.ts';
import { catalog } from './catalog.ts';
import { salaryBand } from './people.ts';
import {
  BANKRUPTCY_DAYS,
  INCORPORATION_FEE_CENTS,
  INSOLVENCY_WARNING_DAYS,
  LOAN_ANNUAL_RATE_BP,
  LOAN_MAX_MRR_MULTIPLE,
  LOAN_MAX_PRINCIPAL_CENTS,
  LOAN_MIN_PRINCIPAL_CENTS,
  LOAN_TERM_MONTHS,
  MAX_EMPLOYEES,
  MAX_MARKETING_DAILY_CENTS,
  MAX_PENDING_OFFERS,
  OFFER_RESOLUTION_DAYS,
  RESERVATION_BP,
  SEAT_REGISTRATION_DAYS,
} from './rules.ts';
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
  /** Founding a company: the fee comes out of the contribution, which must also leave capital in the company. */
  readonly company: { readonly incorporationFeeCents: number; readonly minCapitalCents: number };
  /** Bank loan: principal bounds, terms offered, annual rate and the revenue multiple the bank lends against. */
  readonly loans: {
    readonly minPrincipalCents: number;
    readonly maxPrincipalCents: number;
    readonly maxMrrMultiple: number;
    readonly termMonths: readonly number[];
    readonly annualRateBp: number;
    readonly rateTable: readonly { readonly termMonths: number; readonly annualRateBp: number }[];
  };
  /** Outsourced development: monthly cap and the marginal price tiers (points bought per month). */
  readonly outsourcing: {
    readonly maxMonthlyCents: number;
    readonly tiers: readonly { readonly upToPoints: number | null; readonly upToMonthlyBudgetCents: number | null; readonly centsPerPoint: number }[];
  };
  readonly seats: { readonly registrationDays: number };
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
    company: { incorporationFeeCents: INCORPORATION_FEE_CENTS, minCapitalCents: INCORPORATION_FEE_CENTS + 100 },
    loans: {
      minPrincipalCents: LOAN_MIN_PRINCIPAL_CENTS,
      maxPrincipalCents: LOAN_MAX_PRINCIPAL_CENTS,
      maxMrrMultiple: LOAN_MAX_MRR_MULTIPLE,
      termMonths: [LOAN_TERM_MONTHS],
      annualRateBp: LOAN_ANNUAL_RATE_BP,
      rateTable: [{ termMonths: LOAN_TERM_MONTHS, annualRateBp: LOAN_ANNUAL_RATE_BP }],
    },
    outsourcing: {
      maxMonthlyCents: product.outsourcedDevelopment.maxMonthlyBudgetCents,
      tiers: product.outsourcedDevelopment.tiers.map((t) => ({
        upToPoints: t.upToMonthlyBudgetCents === null ? null : Math.floor(t.upToMonthlyBudgetCents / t.centsPerPoint),
        upToMonthlyBudgetCents: t.upToMonthlyBudgetCents,
        centsPerPoint: t.centsPerPoint,
      })),
    },
    seats: { registrationDays: SEAT_REGISTRATION_DAYS },
  };
}

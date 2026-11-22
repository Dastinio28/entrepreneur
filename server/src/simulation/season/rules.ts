/**
 * Season rule constants (mirrors shared/rules/economy.json and data/products). Money in cents,
 * rates in basis points, development in milli-points.
 */
export const STARTING_CAPITAL_CENTS = 1_000_000;
export const INCORPORATION_FEE_CENTS = 25_000;
export const FOUNDER_DEV_MILLI_PER_DAY = 6_000;
export const DEV_BASE_MILLI_PER_DAY = 12_000;
export const EMPLOYER_COSTS_BP = 3_000;
export const SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS = 8_000;
export const CARD_FEE_BP = 290;
export const MAX_EMPLOYEES = 25;
export const MAX_MARKETING_DAILY_CENTS = 500_000;
export const BANKRUPTCY_DAYS = 60;
export const CANDIDATES_PER_ROLE = 8;
export const SALARY_CUT_MOTIVATION_HIT = 10;

/** Days an offer waits before the candidate decides (ECONOMY_RULES 16.9). */
export const OFFER_RESOLUTION_DAYS = 3;
/** Hiring offers a company may have waiting at once. */
export const MAX_PENDING_OFFERS = 5;
/** Days a resolved offer stays visible before it is pruned. */
export const RESOLVED_OFFER_KEEP_DAYS = 30;
/** A candidate accepts nothing below this share of the asking salary (bp). */
export const RESERVATION_BP = 9_000;
/** Overdue payroll or loan days before the company is insolvent (warning) and bankrupt. */
export const INSOLVENCY_WARNING_DAYS = 30;
/** Runway (months) under which the low-runway notification fires, and the critical level. */
export const LOW_RUNWAY_MONTHS = 3;
export const CRITICAL_RUNWAY_MONTHS = 1.5;
/** Notifications kept per human participant. */
export const MAX_NOTIFICATIONS_KEPT = 60;
/** Notifications the view returns. */
export const NOTIFICATIONS_IN_VIEW = 30;

/** Game days a human may claim a seat; unclaimed seats then become AI stand-ins (ECONOMY_RULES 31). */
export const SEAT_REGISTRATION_DAYS = 14;
/** Bank loan terms (commands-finance.ts): the bank lends up to 6 months of MRR. */
export const LOAN_MIN_PRINCIPAL_CENTS = 100_000;
export const LOAN_MAX_PRINCIPAL_CENTS = 10_000_000;
export const LOAN_MAX_MRR_MULTIPLE = 6;
export const LOAN_ANNUAL_RATE_BP = 800;
export const LOAN_TERM_MONTHS = 24;

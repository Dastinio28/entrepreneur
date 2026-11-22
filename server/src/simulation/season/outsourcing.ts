/**
 * Outsourced development pricing: tiered marginal cost per development point (ECONOMY_RULES).
 */
import { catalog } from './catalog.ts';
import { DAYS_PER_MONTH } from './state.ts';

/** Daily outsourced spend (cents) and the milli-points it buys at marginal tier prices (ECONOMY_RULES). */
export function outsourcedDaily(monthlyBudgetCents: number): { cents: number; milli: number } {
  if (monthlyBudgetCents <= 0) return { cents: 0, milli: 0 };
  const cents = Math.floor(monthlyBudgetCents / DAYS_PER_MONTH);
  let milli = 0;
  let floor = 0;
  for (const t of catalog().product.outsourcedDevelopment.tiers) {
    const capDaily = t.upToMonthlyBudgetCents === null ? cents : Math.floor(t.upToMonthlyBudgetCents / DAYS_PER_MONTH);
    const inTier = Math.max(0, Math.min(cents, capDaily) - floor);
    milli += Math.floor((inTier * 1000) / t.centsPerPoint);
    floor = Math.max(floor, capDaily);
    if (floor >= cents) break;
  }
  return { cents, milli };
}

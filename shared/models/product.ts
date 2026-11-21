import type { SegmentId } from '../constants/catalog-ids.ts';
import type { Bp, Cents, CompanyId, Milli, ProductId, Tick } from './primitives.ts';

export type ProductStatus = 'in_development' | 'live' | 'retired';

export interface Product {
  readonly id: ProductId;
  readonly companyId: CompanyId;
  readonly name: string;
  readonly status: ProductStatus;
  /** Quality points, 0 to 1000. */
  readonly qualityPoints: number;
  readonly developmentPointsMilli: Milli;
  /** Subscription price per account per month. */
  readonly priceCents: Cents;
  readonly targetSegmentIds: readonly SegmentId[];
  readonly launchedTick?: Tick;
}

export interface ProductSegmentState {
  readonly productId: ProductId;
  readonly segmentId: SegmentId;
  readonly activeCustomers: number;
  readonly leadsMilli: Milli;
  readonly mrrCents: Cents;
  /** Fractional churn carried between daily churn runs. */
  readonly churnCarryMilli: Milli;
}

export interface MarketingBudget {
  readonly productId: ProductId;
  readonly dailyBudgetCents: Cents;
  /** Share of the budget per target segment; sums to 10,000. */
  readonly segmentWeightsBp: Readonly<Partial<Record<SegmentId, Bp>>>;
}

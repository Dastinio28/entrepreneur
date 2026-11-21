import type { SegmentId } from '../constants/catalog-ids.ts';
import type { Bp } from './primitives.ts';

export interface SegmentMarketState {
  readonly segmentId: SegmentId;
  /** Customers that could still buy a product in this segment. */
  readonly potentialCustomers: number;
  /** Event-driven demand modifier, 10,000 = neutral. */
  readonly demandModifierBp: Bp;
  /** Event-driven price sensitivity modifier, 10,000 = neutral. */
  readonly priceSensitivityModifierBp: Bp;
}

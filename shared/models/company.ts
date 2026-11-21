import type { IndustryId } from '../constants/catalog-ids.ts';
import type { CompanyId, EntityId, Tick } from './primitives.ts';

export type CompanyStatus = 'active' | 'insolvent' | 'bankrupt';

export interface CapTableEntry {
  readonly holderEntityId: EntityId;
  readonly shares: number;
}

export interface Company {
  readonly id: CompanyId;
  readonly name: string;
  readonly founderEntityId: EntityId;
  readonly industryId: IndustryId;
  readonly status: CompanyStatus;
  readonly foundedTick: Tick;
  readonly sharesOutstanding: number;
  readonly capTable: readonly CapTableEntry[];
  readonly office: 'home_office';
}

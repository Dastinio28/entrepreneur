import type { InvestorArchetypeId } from '../constants/catalog-ids.ts';
import type { Bp, Cents, CompanyId, LoanId, OfferId, Tick } from './primitives.ts';

export interface Loan {
  readonly id: LoanId;
  readonly companyId: CompanyId;
  readonly principalCents: Cents;
  readonly annualRateBp: Bp;
  readonly termMonths: number;
  readonly outstandingCents: Cents;
  readonly monthlyPaymentCents: Cents;
  readonly startTick: Tick;
}

export type InvestorOfferStatus = 'open' | 'accepted' | 'declined' | 'expired';

export interface InvestorOffer {
  readonly id: OfferId;
  readonly companyId: CompanyId;
  readonly archetypeId: InvestorArchetypeId;
  readonly amountCents: Cents;
  readonly preMoneyValuationCents: Cents;
  readonly expiresTick: Tick;
  readonly status: InvestorOfferStatus;
}

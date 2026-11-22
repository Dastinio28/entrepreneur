/**
 * Season state: everything the authoritative server knows about one season. Plain data except
 * the ledger, which is rebuilt from its journal when a season is loaded (persistence/season-store).
 */
import type { AiProfileId, RoleId, SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { NotificationKind, NotificationSeverity } from '../../../../shared/models/notification.ts';
import type { Ledger } from '../finance/ledger.ts';
import type { RngState } from '../random/prng.ts';

export type SegmentMap<T> = Record<SegmentId, T>;

export function segmentMap<T>(make: (id: SegmentId) => T): SegmentMap<T> {
  const out = {} as SegmentMap<T>;
  for (const id of SEGMENT_IDS) out[id] = make(id);
  return out;
}

export interface Candidate {
  readonly id: string;
  readonly name: string;
  readonly role: RoleId;
  readonly skill: number;
  readonly experienceYears: number;
  readonly askingSalaryCents: number;
  /** Day after which the candidate leaves the pool unhired. */
  readonly availableUntilDay: number;
}

export interface Employee {
  readonly id: string;
  readonly name: string;
  readonly role: RoleId;
  readonly skill: number;
  readonly experienceYears: number;
  salaryCents: number;
  motivation: number;
  readonly hiredDay: number;
}

export type ProductStatus = 'in_development' | 'live' | 'retired';

export interface Product {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly segments: SegmentId[];
  priceCents: number;
  status: ProductStatus;
  /** Development point stock in milli-points. */
  devMilli: number;
  quality: number;
  launchedDay: number | null;
  /** Daily marketing budget in cents, split evenly over the product's segments. */
  marketingDailyCents: number;
  awarenessBp: SegmentMap<number>;
  customers: SegmentMap<number>;
  acquireCarryMilli: SegmentMap<number>;
  churnCarryMilli: SegmentMap<number>;
  /** Customers gained and lost during the current month, per segment (KPIs). */
  gainedThisMonth: number;
  lostThisMonth: number;
}

export interface PendingInvoice {
  readonly amountCents: number;
  readonly badDebtBp: number;
  readonly dueDay: number;
}

export interface MonthlySnapshot {
  readonly month: number;
  readonly mrrCents: number;
  readonly revenueCents: number;
  readonly operatingProfitCents: number;
  readonly cashCents: number;
  readonly customers: number;
  readonly churnedCustomers: number;
  readonly payrollPaidOnTime: boolean;
}

export type CompanyStatus = 'active' | 'bankrupt';

export type HireOfferStatus = 'pending' | 'accepted' | 'rejected' | 'withdrawn' | 'expired';

/** A salary offer from one company to one candidate; resolved at the daily tick on `resolvesDay`. */
export interface HireOffer {
  readonly id: string;
  readonly companyId: string;
  readonly candidateId: string;
  readonly candidateName: string;
  readonly role: RoleId;
  readonly salaryCents: number;
  status: HireOfferStatus;
  readonly createdDay: number;
  readonly resolvesDay: number;
  /** Day the offer left `pending`; null while pending. */
  resolvedDay: number | null;
}

/** A notification stored for one human participant (the view strips `participantId`). */
export interface StoredNotification {
  readonly id: string;
  readonly participantId: string;
  readonly day: number;
  readonly kind: NotificationKind;
  readonly severity: NotificationSeverity;
  readonly title: string;
  readonly body: string;
}

export interface Company {
  readonly id: string;
  readonly ownerId: string;
  readonly name: string;
  readonly foundedDay: number;
  status: CompanyStatus;
  productIds: string[];
  employees: Employee[];
  pendingInvoices: PendingInvoice[];
  /** First day payroll could not be paid in full; null when payroll is up to date. */
  payrollOverdueSinceDay: number | null;
  firstToMarketCount: number;
  history: MonthlySnapshot[];
  /** Founder ownership in bp (10,000 = 100%); equity rounds dilute it. */
  founderStakeBp: number;
  offers: FinancingOffer[];
  loans: Loan[];
  /** Monthly outsourced development budget in cents (paid daily); absent in older saves = 0. */
  outsourcedMonthlyCents?: number;
  /** Day each alert kind last fired, so warnings repeat at most once per cooldown; absent in older saves. */
  alertDays?: Record<string, number>;
}

/** Amortizing bank loan: equal principal each month plus interest on the outstanding balance. */
export interface Loan {
  readonly id: string;
  readonly principalCents: number;
  outstandingCents: number;
  readonly annualRateBp: number;
  readonly termMonths: number;
  monthsPaid: number;
}

export interface FinancingOffer {
  readonly id: string;
  readonly archetypeId: string;
  readonly investorName: string;
  readonly amountCents: number;
  readonly preMoneyCents: number;
  readonly stakeBp: number;
  readonly expiresDay: number;
}

/** Identity an unclaimed human seat takes when the registration window closes (seeded at season creation). */
export interface StandInIdentity {
  readonly name: string;
  readonly aiProfileId: AiProfileId;
  readonly aiCompanyName: string;
}

export interface Participant {
  readonly id: string;
  /** Founder name; replaced by the stand-in identity when an unclaimed seat turns into an AI stand-in. */
  name: string;
  /** `human` until the seat is converted: an unclaimed human seat becomes an AI stand-in (see seats.ts). */
  kind: 'human' | 'ai';
  readonly personEntityId: string;
  aiProfileId: AiProfileId | null;
  /** AI identity from data/competitors (company name to use), null for humans. */
  aiCompanyName: string | null;
  companyId: string | null;
  connected: boolean;
  /** Account that owns this seat when the player signed in with an account (set by the auth layer); season history matches on it. */
  accountId?: string;
  /** Human seats only: the AI identity the seat takes if nobody claims it before the window closes. */
  standIn?: StandInIdentity;
  /** True once an unclaimed human seat was converted into an AI stand-in. */
  standInActive?: boolean;
}

export interface MarketSegmentState {
  potentialCustomers: number;
  qualityExpectation: number;
  /** First product that went live in this segment, for the first-mover bonus. */
  firstLiveProductId: string | null;
  firstLiveDay: number | null;
}

export interface ActiveEvent {
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly startDay: number;
  readonly endDay: number;
  /** Segment the event applies to; null means every segment. */
  readonly segment: SegmentId | null;
  readonly effects: readonly { readonly target: string; readonly deltaBp: number }[];
}

export interface NewsItem {
  readonly day: number;
  readonly text: string;
}

export interface SeasonState {
  readonly schemaVersion: 1;
  readonly seasonId: string;
  readonly seed: string;
  readonly capacity: number;
  /** Game days during which a human may still claim a seat; absent in older saves = 14 (seats.ts). */
  readonly registrationDays?: number;
  /** Current simulation day (0-based). The engine advances one day per step. */
  day: number;
  readonly endDay: number;
  status: 'running' | 'ended';
  ledger: Ledger;
  rng: RngState;
  nextId: number;
  participants: Participant[];
  companies: Company[];
  products: Product[];
  candidates: Candidate[];
  market: SegmentMap<MarketSegmentState>;
  events: ActiveEvent[];
  /** Event id → first day it may trigger again. */
  eventCooldowns: Record<string, number>;
  news: NewsItem[];
  /** Hiring offers of every company (humans and AI); resolved offers are pruned after 30 days. Absent in older saves. */
  hireOffers: HireOffer[];
  /** Notifications of the human participants, oldest first, capped per participant. Absent in older saves. */
  notifications: StoredNotification[];
}

export const DAYS_PER_MONTH = 30;
export const TICKS_PER_DAY = 24;

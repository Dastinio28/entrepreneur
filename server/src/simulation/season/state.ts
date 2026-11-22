/**
 * Season state: everything the authoritative server knows about one season. Plain data except
 * the ledger, which is rebuilt from its journal when a season is loaded (persistence/season-store).
 */
import type { AiProfileId, RoleId, SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { NotificationKind, NotificationSeverity } from '../../../../shared/models/notification.ts';
import type { FounderActivityId } from '../../../../shared/schemas/data/founder-needs.ts';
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
  /** Hour of the current day (0-23); the season advances one hour per tick (`tick = day * 24 + hour`). Absent = 0. */
  hour?: number;
  /** Founder needs, one record per participant; created by the first hourly step (absent in daily-only runs and older saves). */
  founders?: FounderState[];
  /** Relations, reputation, partnerships, founder loans and hostile actions; created on first use. */
  social?: SocialState;
}

export type FounderActivity = FounderActivityId;

/** A founder's body and mind (ECONOMY_RULES 32). Needs are integers 0-100. */
export interface FounderState {
  readonly participantId: string;
  /** Home in the city layout (`homes[slot]`): the seat's index in the season. */
  readonly homeSlot: number;
  energy: number;
  physical: number;
  mental: number;
  activity: FounderActivity;
  placeId: string | null;
  workedHoursToday: number;
  sleptHoursToday: number;
  /** Effective work of the current day in milli-hours (hours worked × need multiplier). */
  workMilliToday: number;
  /** Effective work of the previous day, kept for the view (productivity of yesterday). */
  lastDayWorkMilli: number;
  /** Consecutive hours with energy under the burnout threshold. */
  lowEnergyHours: number;
  /** First day the founder may work again after a burnout; null when not in burnout. */
  burnoutUntilDay: number | null;
  /** Day the founder last met clients (MEET_CLIENTS), null if never. */
  meetClientsDay: number | null;
}

export type PartnershipKind = 'co_marketing' | 'referral';
export type PartnershipStatus = 'proposed' | 'active' | 'ended' | 'declined' | 'expired';

export interface Partnership {
  readonly id: string;
  readonly kind: PartnershipKind;
  readonly proposerId: string;
  readonly partnerId: string;
  readonly days: number;
  /** Co-marketing: total budget, half paid by each side on acceptance. 0 for referral. */
  readonly budgetCents: number;
  status: PartnershipStatus;
  readonly createdDay: number;
  readonly expiresDay: number;
  startDay: number | null;
  endsDay: number | null;
  /** Referral: fractional referred customers carried per receiving company id, in milli-customers. */
  carryMilli?: Record<string, number>;
}

export type FounderLoanStatus = 'offered' | 'active' | 'repaid' | 'defaulted' | 'declined' | 'expired';

export interface FounderLoan {
  readonly id: string;
  readonly lenderId: string;
  readonly borrowerId: string;
  readonly amountCents: number;
  readonly rateBp: number;
  readonly termDays: number;
  /** True when the lender lends personal cash, false for company cash. */
  readonly fromPersonal: boolean;
  /** Ledger entity that lends (the lender's person or company) and the borrowing company. */
  readonly lenderEntityId: string;
  readonly borrowerCompanyId: string;
  status: FounderLoanStatus;
  outstandingCents: number;
  readonly installments: number;
  installmentsPaid: number;
  readonly expiresDay: number;
  startDay: number | null;
  nextDueDay: number | null;
}

export type HostileKind = 'poach' | 'smear' | 'price_war';
export type HostileStatus = 'pending' | 'active' | 'succeeded' | 'failed' | 'ended';

export interface HostileAction {
  readonly id: string;
  readonly kind: HostileKind;
  readonly byId: string;
  readonly targetId: string;
  status: HostileStatus;
  readonly startTick: number;
  /** Poach: tick the attempt resolves. */
  readonly resolvesTick: number | null;
  /** Smear and price war: last day of the effect. */
  endsDay: number;
  readonly employeeId: string | null;
  readonly salaryCents: number;
  retentionBonusCents: number;
  readonly budgetCents: number;
  prBudgetCents: number;
  /** Smear: daily relative awareness loss in bp after the PR response. */
  effectBp: number;
  readonly segmentId: SegmentId | null;
}

export interface FeedItem {
  readonly day: number;
  readonly hour: number;
  readonly text: string;
  readonly kind: string;
}

export interface SocialState {
  /** Pair key `a|b` (ids sorted) -> relation score -100..+100. Absent pairs are 0. */
  relations: Record<string, number>;
  /** `actor>target:kind` -> first tick the interaction is allowed again. */
  cooldowns: Record<string, number>;
  friendRequests: { readonly fromId: string; readonly toId: string; readonly expiresDay: number }[];
  peaceProposals: { readonly fromId: string; readonly toId: string; readonly expiresDay: number }[];
  partnerships: Partnership[];
  founderLoans: FounderLoan[];
  hostile: HostileAction[];
  /** Participant id -> public reputation 0-100 (absent = the starting value). */
  reputation: Record<string, number>;
  feed: FeedItem[];
}

export const DAYS_PER_MONTH = 30;
export const TICKS_PER_DAY = 24;

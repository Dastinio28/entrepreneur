/**
 * Season engine v1: the authoritative SaaS economy. Pure TypeScript, no I/O, deterministic for
 * a given seed and command sequence. Human and AI commands go through the same `applyCommand`.
 *
 * v1 simplification (documented in ECONOMY_RULES "Implementation status"): the engine steps one
 * game DAY at a time (24 ticks); hourly processes of the full spec are aggregated per day.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import type { AiProfileId, RoleId, SegmentId } from '../../../../shared/constants/catalog-ids.ts';
import { ROLE_IDS, SEGMENT_IDS } from '../../../../shared/constants/catalog-ids.ts';
import type { JournalEntryDraft, Tick } from '../../../../shared/models/index.ts';
import type { TransactionType } from '../../../../shared/constants/transaction-types.ts';
import { capitalContributionDraft, incorporationFeeDraft, seasonEndowmentDraft } from '../finance/entries.ts';
import { balanceOf, createLedger, postEntry, registerEntity, toEntry } from '../finance/ledger.ts';
import { incomeStatement } from '../finance/statements.ts';
import { createRng, fromState } from '../random/prng.ts';
import type { Rng } from '../random/prng.ts';
import { catalog, qualityFromPoints, roleData, segmentData } from './catalog.ts';
import { modifierBp, updateEvents } from './events.ts';
import { closeRound, evaluateRequest, investorArchetypes, OFFER_VALIDITY_DAYS } from './financing.ts';
import type { Company, Employee, Participant, Product, SeasonState } from './state.ts';
import { DAYS_PER_MONTH, TICKS_PER_DAY, segmentMap } from './state.ts';

// ---------------------------------------------------------------- constants (economy.json)
export const STARTING_CAPITAL_CENTS = 1_000_000;
export const INCORPORATION_FEE_CENTS = 25_000;
const FOUNDER_DEV_MILLI_PER_DAY = 6_000;
const DEV_BASE_MILLI_PER_DAY = 12_000;
const EMPLOYER_COSTS_BP = 3_000;
const SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS = 8_000;
const CARD_FEE_BP = 290;
const MAX_EMPLOYEES = 25;
const MAX_MARKETING_DAILY_CENTS = 500_000;
const BANKRUPTCY_DAYS = 60;
const CANDIDATES_PER_ROLE = 8;

// ---------------------------------------------------------------- small helpers
type Line = JournalEntryDraft['lines'][number];

function line(entityId: string, code: number, debit: number, credit: number): Line {
  return { entityId, accountCode: code, debitCents: debit, creditCents: credit } as Line;
}

function tickOf(state: SeasonState): Tick {
  return (state.day * TICKS_PER_DAY) as Tick;
}

function post(state: SeasonState, draft: JournalEntryDraft): void {
  state.ledger = postEntry(state.ledger, toEntry(state.ledger, draft));
}

function entry(state: SeasonState, type: TransactionType, memo: string, lines: Line[]): void {
  post(state, { tick: tickOf(state), type, memo, causeId: null, lines } as JournalEntryDraft);
}

function newId(state: SeasonState, prefix: string): string {
  state.nextId += 1;
  return `${prefix}_${state.nextId}`;
}

function roundDiv(n: number, d: number): number {
  return Math.round(n / d);
}

export function cashOf(state: SeasonState, entityId: string): number {
  return balanceOf(state.ledger, entityId, ACCOUNTS.CASH.code);
}

export function companyById(state: SeasonState, id: string): Company | undefined {
  return state.companies.find((c) => c.id === id);
}

export function productsOf(state: SeasonState, company: Company): Product[] {
  return state.products.filter((p) => p.companyId === company.id && p.status !== 'retired');
}

export function mrrOf(state: SeasonState, company: Company): number {
  let total = 0;
  for (const p of productsOf(state, company)) for (const s of SEGMENT_IDS) total += p.customers[s] * p.priceCents;
  return total;
}

export function customersOf(state: SeasonState, company: Company): number {
  let total = 0;
  for (const p of productsOf(state, company)) for (const s of SEGMENT_IDS) total += p.customers[s];
  return total;
}

/** Monthly payroll cost (salary + employer costs) of the current team. */
export function monthlyPayrollOf(company: Company): number {
  return company.employees.reduce((n, e) => n + e.salaryCents + roundDiv(e.salaryCents * EMPLOYER_COSTS_BP, 10000), 0);
}

/** Recurring monthly outflow estimate used for runway: payroll, tools, marketing, hosting. */
export function monthlyBurnOf(state: SeasonState, company: Company): number {
  const marketing = productsOf(state, company).reduce((n, p) => n + p.marketingDailyCents * DAYS_PER_MONTH, 0);
  let hosting = 0;
  for (const p of productsOf(state, company))
    for (const s of SEGMENT_IDS) hosting += p.customers[s] * segmentData(s).hostingCostPerCustomerMonthlyCents;
  return monthlyPayrollOf(company) + company.employees.length * SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS + marketing + hosting + outsourcedDaily(company.outsourcedMonthlyCents ?? 0).cents * DAYS_PER_MONTH;
}

/** Productivity in bp (ECONOMY_RULES 16.2): skill × experience × motivation. */
export function productivityBp(e: Employee): number {
  const skillBp = 6000 + 80 * e.skill;
  const expBp = 9000 + 150 * Math.min(e.experienceYears, 10);
  const motBp = 5000 + 50 * e.motivation;
  return Math.floor((((skillBp * expBp) / 10000) * motBp) / 10000);
}

// ---------------------------------------------------------------- season creation
export interface SeasonSetup {
  readonly seasonId: string;
  readonly seed: string;
  readonly humans: readonly { readonly id: string; readonly name: string }[];
  /** Total competitors; empty seats are filled with AI companies (default 8). */
  readonly capacity?: number;
  /** Season length in days (default 720 = 24 game months). */
  readonly lengthDays?: number;
}

const AI_PROFILE_ORDER: AiProfileId[] = [
  'growth_hacker',
  'financial_manager',
  'innovator',
  'aggressive_competitor',
  'strategic_entrepreneur',
];

export function createSeason(setup: SeasonSetup): SeasonState {
  const capacity = setup.capacity ?? 8;
  if (setup.humans.length > capacity) throw new Error('More humans than seats');
  const ids = new Set(setup.humans.map((h) => h.id));
  if (ids.size !== setup.humans.length) throw new Error('Duplicate human id');
  const rng = createRng(setup.seed);
  const state: SeasonState = {
    schemaVersion: 1,
    seasonId: setup.seasonId,
    seed: setup.seed,
    capacity,
    day: 0,
    endDay: setup.lengthDays ?? 720,
    status: 'running',
    ledger: createLedger(setup.seasonId),
    rng: rng.getState(),
    nextId: 0,
    participants: [],
    companies: [],
    products: [],
    candidates: [],
    market: segmentMap((s) => ({
      potentialCustomers: segmentData(s).potentialCustomers,
      qualityExpectation: segmentData(s).qualityExpectationPoints,
      firstLiveProductId: null,
      firstLiveDay: null,
    })),
    events: [],
    eventCooldowns: {},
    news: [],
  };
  const addParticipant = (p: Omit<Participant, 'personEntityId' | 'companyId' | 'connected'>) => {
    const participant: Participant = { ...p, personEntityId: `person_${p.id}`, companyId: null, connected: false };
    state.ledger = registerEntity(state.ledger, participant.personEntityId, 'person');
    post(state, seasonEndowmentDraft(participant.personEntityId, 0 as Tick, STARTING_CAPITAL_CENTS));
    state.participants.push(participant);
  };
  for (const h of setup.humans) addParticipant({ id: h.id, name: h.name, kind: 'human', aiProfileId: null, aiCompanyName: null });
  const identities = rng.shuffle(catalog().aiCompanies);
  for (let i = 0; i < capacity - setup.humans.length; i++) {
    const identity = identities[i % identities.length]!;
    addParticipant({
      id: `ai_${i + 1}`,
      name: identity.founderName,
      kind: 'ai',
      aiProfileId: AI_PROFILE_ORDER[i % AI_PROFILE_ORDER.length]!,
      aiCompanyName: identity.companyName,
    });
  }
  state.rng = rng.getState();
  withRng(state, (r) => refreshCandidates(state, r));
  state.news.push({ day: 0, text: `Season ${setup.seasonId} started with ${setup.humans.length} human and ${capacity - setup.humans.length} AI founders.` });
  return state;
}

function withRng<T>(state: SeasonState, fn: (rng: Rng) => T): T {
  const rng = fromState(state.rng);
  const out = fn(rng);
  state.rng = rng.getState();
  return out;
}

// ---------------------------------------------------------------- candidate market (shared)
function nameFor(rng: Rng): string {
  const names = catalog().employeeNames;
  return `${rng.pick(names.firstNames)} ${rng.pick(names.lastNames)}`;
}

function refreshCandidates(state: SeasonState, rng: Rng): void {
  state.candidates = state.candidates.filter((c) => c.availableUntilDay > state.day);
  const salaryBp = 10000 + modifierBp(state, 'salary_market', null);
  for (const role of ROLE_IDS) {
    const r = roleData(role);
    let count = state.candidates.filter((c) => c.role === role).length;
    while (count < CANDIDATES_PER_ROLE) {
      const skill = Math.round((rng.nextInt(10, 95) + rng.nextInt(10, 95) + rng.nextInt(10, 95) + rng.nextInt(10, 95)) / 4);
      const experienceYears = Math.max(0, Math.min(20, Math.round((skill - 30) / 8) + rng.nextInt(-2, 2)));
      const base = r.salaryMonthlyMinCents + Math.floor(((r.salaryMonthlyMaxCents - r.salaryMonthlyMinCents) * (skill - 10)) / 85);
      const asking = Math.round((base * salaryBp) / 10000 / 1000) * 1000;
      state.candidates.push({
        id: newId(state, 'cand'),
        name: nameFor(rng),
        role,
        skill,
        experienceYears,
        askingSalaryCents: asking,
        availableUntilDay: state.day + rng.nextInt(14, 45),
      });
      count++;
    }
  }
}

// ---------------------------------------------------------------- commands
export type Command =
  | { type: 'CREATE_COMPANY'; name: string; contributionCents: number }
  | { type: 'TOP_UP_CAPITAL'; amountCents: number }
  | { type: 'CREATE_PRODUCT'; name: string; segments: SegmentId[]; priceCents: number }
  | { type: 'SET_PRODUCT_PRICE'; productId: string; priceCents: number }
  | { type: 'LAUNCH_PRODUCT'; productId: string }
  | { type: 'SET_MARKETING_BUDGET'; productId: string; dailyBudgetCents: number }
  | { type: 'HIRE_CANDIDATE'; candidateId: string }
  | { type: 'FIRE_EMPLOYEE'; employeeId: string }
  | { type: 'REQUEST_FINANCING'; archetypeId: string; amountCents: number }
  | { type: 'ACCEPT_OFFER'; offerId: string }
  | { type: 'DECLINE_OFFER'; offerId: string }
  | { type: 'REQUEST_LOAN'; amountCents: number }
  | { type: 'SET_OUTSOURCED_DEV_BUDGET'; monthlyBudgetCents: number }
  | { type: 'SET_EMPLOYEE_SALARY'; employeeId: string; salaryCents: number };

export type CommandResult = { ok: true; id?: string } | { ok: false; code: string; message: string };

function fail(code: string, message: string): CommandResult {
  return { ok: false, code, message };
}

const isInt = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v);
const isName = (v: unknown): v is string => typeof v === 'string' && v.trim().length >= 2 && v.length <= 40;

/** Validates untrusted input (from the network or an AI) into a Command, or returns an error. */
export function parseCommand(raw: unknown): Command | CommandResult {
  if (typeof raw !== 'object' || raw === null) return fail('INVALID', 'Command must be an object');
  const c = raw as Record<string, unknown>;
  switch (c.type) {
    case 'CREATE_COMPANY':
      if (!isName(c.name) || !isInt(c.contributionCents)) return fail('INVALID', 'name and contributionCents required');
      return { type: 'CREATE_COMPANY', name: c.name.trim(), contributionCents: c.contributionCents };
    case 'TOP_UP_CAPITAL':
      if (!isInt(c.amountCents)) return fail('INVALID', 'amountCents required');
      return { type: 'TOP_UP_CAPITAL', amountCents: c.amountCents };
    case 'CREATE_PRODUCT': {
      const segs = c.segments;
      if (!isName(c.name) || !isInt(c.priceCents) || !Array.isArray(segs) || segs.length === 0) return fail('INVALID', 'name, segments, priceCents required');
      if (!segs.every((s) => (SEGMENT_IDS as readonly unknown[]).includes(s)) || new Set(segs).size !== segs.length) return fail('INVALID', 'Unknown or duplicate segment');
      return { type: 'CREATE_PRODUCT', name: c.name.trim(), segments: segs as SegmentId[], priceCents: c.priceCents };
    }
    case 'SET_PRODUCT_PRICE':
      if (typeof c.productId !== 'string' || !isInt(c.priceCents)) return fail('INVALID', 'productId and priceCents required');
      return { type: 'SET_PRODUCT_PRICE', productId: c.productId, priceCents: c.priceCents };
    case 'LAUNCH_PRODUCT':
      if (typeof c.productId !== 'string') return fail('INVALID', 'productId required');
      return { type: 'LAUNCH_PRODUCT', productId: c.productId };
    case 'SET_MARKETING_BUDGET':
      if (typeof c.productId !== 'string' || !isInt(c.dailyBudgetCents)) return fail('INVALID', 'productId and dailyBudgetCents required');
      return { type: 'SET_MARKETING_BUDGET', productId: c.productId, dailyBudgetCents: c.dailyBudgetCents };
    case 'HIRE_CANDIDATE':
      if (typeof c.candidateId !== 'string') return fail('INVALID', 'candidateId required');
      return { type: 'HIRE_CANDIDATE', candidateId: c.candidateId };
    case 'FIRE_EMPLOYEE':
      if (typeof c.employeeId !== 'string') return fail('INVALID', 'employeeId required');
      return { type: 'FIRE_EMPLOYEE', employeeId: c.employeeId };
    case 'REQUEST_FINANCING':
      if (typeof c.archetypeId !== 'string' || !isInt(c.amountCents)) return fail('INVALID', 'archetypeId and amountCents required');
      return { type: 'REQUEST_FINANCING', archetypeId: c.archetypeId, amountCents: c.amountCents };
    case 'REQUEST_LOAN':
      if (!isInt(c.amountCents)) return fail('INVALID', 'amountCents required');
      return { type: 'REQUEST_LOAN', amountCents: c.amountCents };
    case 'SET_OUTSOURCED_DEV_BUDGET':
      if (!isInt(c.monthlyBudgetCents)) return fail('INVALID', 'monthlyBudgetCents required');
      return { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: c.monthlyBudgetCents };
    case 'SET_EMPLOYEE_SALARY':
      if (typeof c.employeeId !== 'string' || !isInt(c.salaryCents)) return fail('INVALID', 'employeeId and salaryCents required');
      return { type: 'SET_EMPLOYEE_SALARY', employeeId: c.employeeId, salaryCents: c.salaryCents };
    case 'ACCEPT_OFFER':
    case 'DECLINE_OFFER':
      if (typeof c.offerId !== 'string') return fail('INVALID', 'offerId required');
      return { type: c.type, offerId: c.offerId };
    default:
      return fail('UNKNOWN_COMMAND', `Unknown or unsupported command type ${String(c.type)}`);
  }
}

function ownProduct(state: SeasonState, company: Company, productId: string): Product | undefined {
  return state.products.find((p) => p.id === productId && p.companyId === company.id && p.status !== 'retired');
}

/** Applies one validated command for a participant. Never trusts the caller beyond its identity. */
export function applyCommand(state: SeasonState, participantId: string, raw: unknown): CommandResult {
  if (state.status !== 'running') return fail('SEASON_ENDED', 'The season is over');
  const participant = state.participants.find((p) => p.id === participantId);
  if (participant === undefined) return fail('UNKNOWN_PARTICIPANT', 'Not a participant of this season');
  const parsed = parseCommand(raw);
  if ('ok' in parsed) return parsed;
  const cmd = parsed;
  const product = catalog().product;

  if (cmd.type === 'CREATE_COMPANY') {
    if (participant.companyId !== null) return fail('ALREADY_FOUNDED', 'You already run a company this season');
    const personCash = cashOf(state, participant.personEntityId);
    if (cmd.contributionCents < INCORPORATION_FEE_CENTS + 100) return fail('TOO_LOW', 'Contribution must cover the €250 incorporation fee');
    if (cmd.contributionCents > personCash) return fail('INSUFFICIENT_PERSONAL_FUNDS', 'Not enough personal cash');
    const company: Company = {
      id: newId(state, 'company'),
      ownerId: participant.id,
      name: cmd.name,
      foundedDay: state.day,
      status: 'active',
      productIds: [],
      employees: [],
      pendingInvoices: [],
      payrollOverdueSinceDay: null,
      firstToMarketCount: 0,
      history: [],
      founderStakeBp: 10000,
      offers: [],
      loans: [],
    };
    state.ledger = registerEntity(state.ledger, company.id, 'company');
    post(state, capitalContributionDraft(participant.personEntityId, company.id, tickOf(state), cmd.contributionCents, null));
    post(state, incorporationFeeDraft(company.id, tickOf(state), null, INCORPORATION_FEE_CENTS));
    state.companies.push(company);
    participant.companyId = company.id;
    state.news.push({ day: state.day, text: `${cmd.name} was founded by ${participant.name}.` });
    return { ok: true, id: company.id };
  }

  const company = participant.companyId === null ? undefined : companyById(state, participant.companyId);
  if (company === undefined) return fail('NO_COMPANY', 'Create a company first');
  if (company.status !== 'active') return fail('BANKRUPT', 'Your company is bankrupt');

  switch (cmd.type) {
    case 'TOP_UP_CAPITAL': {
      if (cmd.amountCents <= 0) return fail('INVALID', 'Amount must be positive');
      if (cmd.amountCents > cashOf(state, participant.personEntityId)) return fail('INSUFFICIENT_PERSONAL_FUNDS', 'Not enough personal cash');
      post(state, capitalContributionDraft(participant.personEntityId, company.id, tickOf(state), cmd.amountCents, null));
      return { ok: true };
    }
    case 'CREATE_PRODUCT': {
      if (productsOf(state, company).length >= product.maxProductsPerCompany) return fail('PRODUCT_LIMIT', 'Product limit reached');
      if (cmd.priceCents < product.minPriceCents || cmd.priceCents > product.maxPriceCents) return fail('PRICE_RANGE', 'Price out of range');
      const p: Product = {
        id: newId(state, 'product'),
        companyId: company.id,
        name: cmd.name,
        segments: [...cmd.segments],
        priceCents: cmd.priceCents,
        status: 'in_development',
        devMilli: 0,
        quality: 0,
        launchedDay: null,
        marketingDailyCents: 0,
        awarenessBp: segmentMap(() => 0),
        customers: segmentMap(() => 0),
        acquireCarryMilli: segmentMap(() => 0),
        churnCarryMilli: segmentMap(() => 0),
        gainedThisMonth: 0,
        lostThisMonth: 0,
      };
      state.products.push(p);
      company.productIds.push(p.id);
      return { ok: true, id: p.id };
    }
    case 'SET_PRODUCT_PRICE': {
      const p = ownProduct(state, company, cmd.productId);
      if (p === undefined) return fail('UNKNOWN_PRODUCT', 'Not your product');
      if (cmd.priceCents < product.minPriceCents || cmd.priceCents > product.maxPriceCents) return fail('PRICE_RANGE', 'Price out of range');
      p.priceCents = cmd.priceCents;
      return { ok: true };
    }
    case 'LAUNCH_PRODUCT': {
      const p = ownProduct(state, company, cmd.productId);
      if (p === undefined) return fail('UNKNOWN_PRODUCT', 'Not your product');
      if (p.status === 'live') return fail('ALREADY_LIVE', 'Already live');
      if (p.quality < product.launchThresholdQualityPoints) return fail('QUALITY_TOO_LOW', `Quality must reach ${product.launchThresholdQualityPoints}`);
      p.status = 'live';
      p.launchedDay = state.day;
      for (const s of p.segments) {
        const m = state.market[s];
        if (m.firstLiveProductId === null) {
          m.firstLiveProductId = p.id;
          m.firstLiveDay = state.day;
          company.firstToMarketCount += 1;
        }
      }
      state.news.push({ day: state.day, text: `${company.name} launched ${p.name}.` });
      return { ok: true };
    }
    case 'SET_MARKETING_BUDGET': {
      const p = ownProduct(state, company, cmd.productId);
      if (p === undefined) return fail('UNKNOWN_PRODUCT', 'Not your product');
      if (cmd.dailyBudgetCents < 0 || cmd.dailyBudgetCents > MAX_MARKETING_DAILY_CENTS) return fail('BUDGET_RANGE', 'Budget must be between €0 and €5,000 per day');
      p.marketingDailyCents = cmd.dailyBudgetCents;
      return { ok: true };
    }
    case 'SET_OUTSOURCED_DEV_BUDGET': {
      const max = catalog().product.outsourcedDevelopment.maxMonthlyBudgetCents;
      if (cmd.monthlyBudgetCents < 0 || cmd.monthlyBudgetCents > max) return fail('BUDGET_RANGE', `Outsourcing budget must be between €0 and €${max / 100} per month`);
      company.outsourcedMonthlyCents = cmd.monthlyBudgetCents;
      return { ok: true };
    }
    case 'SET_EMPLOYEE_SALARY': {
      const e = company.employees.find((x) => x.id === cmd.employeeId);
      if (e === undefined) return fail('UNKNOWN_EMPLOYEE', 'Not your employee');
      const band = salaryBand(e.role);
      if (cmd.salaryCents < band.min || cmd.salaryCents > band.max) return fail('SALARY_RANGE', `Salary must be between €${band.min / 100} and €${band.max / 100} per month`);
      if (cmd.salaryCents < e.salaryCents) e.motivation = Math.max(0, e.motivation - SALARY_CUT_MOTIVATION_HIT);
      e.salaryCents = cmd.salaryCents;
      return { ok: true };
    }
    case 'HIRE_CANDIDATE': {
      const candidate = state.candidates.find((c) => c.id === cmd.candidateId);
      if (candidate === undefined) return fail('UNKNOWN_CANDIDATE', 'Candidate no longer available');
      if (company.employees.length >= MAX_EMPLOYEES) return fail('TEAM_LIMIT', 'Team limit reached');
      const fee = candidate.askingSalaryCents; // recruitment fee: one month of salary
      if (cashOf(state, company.id) < fee) return fail('INSUFFICIENT_FUNDS', 'Cannot pay the recruitment fee');
      entry(state, 'RECRUITMENT_FEE', `Recruitment ${candidate.name}`, [
        line(company.id, ACCOUNTS.RECRUITMENT.code, fee, 0),
        line(company.id, ACCOUNTS.CASH.code, 0, fee),
      ]);
      state.candidates = state.candidates.filter((c) => c.id !== candidate.id);
      company.employees.push({
        id: candidate.id.replace('cand', 'emp'),
        name: candidate.name,
        role: candidate.role,
        skill: candidate.skill,
        experienceYears: candidate.experienceYears,
        salaryCents: candidate.askingSalaryCents,
        motivation: 70,
        hiredDay: state.day,
      });
      return { ok: true, id: candidate.id.replace('cand', 'emp') };
    }
    case 'FIRE_EMPLOYEE': {
      const e = company.employees.find((x) => x.id === cmd.employeeId);
      if (e === undefined) return fail('UNKNOWN_EMPLOYEE', 'Not your employee');
      const severance = e.salaryCents;
      if (cashOf(state, company.id) < severance) return fail('INSUFFICIENT_FUNDS', 'Cannot pay severance');
      entry(state, 'SEVERANCE', `Severance ${e.name}`, [
        line(company.id, ACCOUNTS.SEVERANCE.code, severance, 0),
        line(company.id, ACCOUNTS.CASH.code, 0, severance),
      ]);
      company.employees = company.employees.filter((x) => x.id !== e.id);
      return { ok: true };
    }
    case 'REQUEST_FINANCING': {
      const archetype = investorArchetypes().find((a) => a.id === cmd.archetypeId);
      if (archetype === undefined) return fail('UNKNOWN_INVESTOR', 'Unknown investor type');
      if (company.offers.some((o) => o.archetypeId === archetype.id)) return fail('OFFER_PENDING', 'An offer from this investor is already waiting');
      const decision = evaluateRequest(state, company, archetype, cmd.amountCents);
      if (!decision.ok) return decision;
      const offerId = newId(state, 'offer');
      company.offers.push({
        id: offerId,
        archetypeId: archetype.id,
        investorName: archetype.displayName,
        amountCents: cmd.amountCents,
        preMoneyCents: decision.preMoneyCents,
        stakeBp: decision.stakeBp,
        expiresDay: state.day + OFFER_VALIDITY_DAYS,
      });
      return { ok: true, id: offerId };
    }
    case 'REQUEST_LOAN': {
      // The bank lends against recurring revenue: up to 6 months of MRR, €100,000 at most,
      // 24 monthly instalments at 8% a year, and never while payroll is overdue.
      const outstanding = company.loans.reduce((n, l) => n + l.outstandingCents, 0);
      const limit = Math.min(10_000_000, mrrOf(state, company) * 6) - outstanding;
      if (company.payrollOverdueSinceDay !== null) return fail('LOAN_REFUSED', 'The bank refuses while payroll is overdue');
      if (cmd.amountCents < 100_000) return fail('AMOUNT_RANGE', 'Minimum loan is €1,000');
      if (cmd.amountCents > limit) return fail('LOAN_REFUSED', `The bank lends up to ${Math.max(0, Math.floor(limit / 100))} € (6 months of MRR)`);
      const loan = { id: newId(state, 'loan'), principalCents: cmd.amountCents, outstandingCents: cmd.amountCents, annualRateBp: 800, termMonths: 24, monthsPaid: 0 };
      entry(state, 'LOAN_DRAWDOWN', 'Bank loan drawdown', [
        line(company.id, ACCOUNTS.CASH.code, loan.principalCents, 0),
        line(company.id, ACCOUNTS.LOANS_PAYABLE.code, 0, loan.principalCents),
      ]);
      company.loans.push(loan);
      return { ok: true, id: loan.id };
    }
    case 'ACCEPT_OFFER':
    case 'DECLINE_OFFER': {
      const offer = company.offers.find((o) => o.id === cmd.offerId);
      if (offer === undefined) return fail('UNKNOWN_OFFER', 'Offer expired or unknown');
      company.offers = company.offers.filter((o) => o.id !== offer.id);
      if (cmd.type === 'ACCEPT_OFFER') {
        closeRound(state, company, offer.amountCents, offer.stakeBp, offer.investorName);
        state.news.push({ day: state.day, text: `${company.name} raised ${Math.round(offer.amountCents / 100).toLocaleString('en-GB')} € from a ${offer.investorName}.` });
      }
      return { ok: true };
    }
  }
}

// ---------------------------------------------------------------- daily processes
function teamCount(company: Company, role: RoleId): number {
  return company.employees.filter((e) => e.role === role).length;
}

function marketingEfficiencyBp(state: SeasonState, company: Company): number {
  // Diminishing returns: boost = max · P / (P + half), P = summed productivity of specialists.
  const p = company.employees.filter((e) => e.role === 'marketing_specialist').reduce((n, e) => n + productivityBp(e), 0);
  const boost = Math.floor((10000 * p) / (p + 15000));
  return boost + modifierBp(state, 'marketing_efficiency', null);
}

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

function developProducts(state: SeasonState, company: Company): void {
  const live = productsOf(state, company);
  if (live.length === 0) return;
  let output = FOUNDER_DEV_MILLI_PER_DAY;
  const out = outsourcedDaily(company.outsourcedMonthlyCents ?? 0);
  if (out.cents > 0 && cashOf(state, company.id) >= out.cents) {
    entry(state, 'OUTSOURCED_DEVELOPMENT', 'Outsourced development', [
      line(company.id, ACCOUNTS.OUTSOURCED_DEVELOPMENT.code, out.cents, 0),
      line(company.id, ACCOUNTS.CASH.code, 0, out.cents),
    ]);
    output += out.milli;
  }
  for (const e of company.employees) if (e.role === 'developer') output += Math.floor((DEV_BASE_MILLI_PER_DAY * productivityBp(e)) / 10000);
  const share = Math.floor(output / live.length);
  const obsBp = catalog().product.obsolescenceMonthlyBp * (10000 + modifierBp(state, 'obsolescence', null));
  for (const p of live) {
    const loss = Math.round((p.devMilli * obsBp) / (DAYS_PER_MONTH * 10000 * 10000));
    p.devMilli = Math.max(0, p.devMilli - loss + share);
    p.quality = qualityFromPoints(Math.floor(p.devMilli / 1000));
  }
}

function spendMarketing(state: SeasonState, company: Company): void {
  const effBp = 10000 + marketingEfficiencyBp(state, company);
  for (const p of productsOf(state, company)) {
    let paid = 0;
    if (p.marketingDailyCents > 0 && cashOf(state, company.id) >= p.marketingDailyCents) {
      paid = p.marketingDailyCents;
      entry(state, 'MARKETING_SPEND', `Marketing ${p.name}`, [
        line(company.id, ACCOUNTS.MARKETING.code, paid, 0),
        line(company.id, ACCOUNTS.CASH.code, 0, paid),
      ]);
    }
    const perSegment = Math.floor(paid / p.segments.length);
    for (const s of SEGMENT_IDS) {
      const seg = segmentData(s);
      const a = p.awarenessBp[s];
      const targeted = p.segments.includes(s);
      const spendEff = targeted ? Math.floor((perSegment * effBp) / 10000) : 0;
      const gain = spendEff > 0 ? Math.round((seg.awareness.maxDailyGainBp * spendEff) / (spendEff + seg.awareness.halfSaturationDailySpendCents)) : 0;
      const wom = Math.min(
        seg.awareness.wordOfMouthCapBp,
        Math.floor((p.customers[s] * seg.awareness.wordOfMouthMilliBpPerCustomer * (5000 + 10 * p.quality)) / (1000 * 10000)),
      );
      const next = a - Math.round((a * seg.awareness.decayDailyBp) / 10000) + Math.round(((10000 - a) * (gain + wom)) / 10000);
      p.awarenessBp[s] = Math.max(0, Math.min(10000, next));
    }
  }
}

function salesEffectivenessBp(company: Company, segment: SegmentId, leadsPerDay: number): number {
  const sales = segmentData(segment).sales;
  if (sales.requirement === 'none') return 10000;
  const capacityPerDay = (teamCount(company, 'sales_manager') * sales.leadsPerManagerMonthly) / DAYS_PER_MONTH;
  const coverage = leadsPerDay <= 0 ? 1 : Math.min(1, capacityPerDay / leadsPerDay);
  return Math.floor(sales.unassistedConversionBp + (10000 - sales.unassistedConversionBp) * coverage);
}

/** Market simulation for one day: prospects, multinomial-logit choice, conversion, churn. */
function runMarket(state: SeasonState): void {
  const fm = catalog();
  for (const s of SEGMENT_IDS) {
    const seg = segmentData(s);
    const m = state.market[s];
    const live = state.products.filter((p) => p.status === 'live' && p.segments.includes(s));
    const served = state.products.reduce((n, p) => n + p.customers[s], 0);
    const potential = Math.floor((m.potentialCustomers * (10000 + modifierBp(state, 'market_size', s))) / 10000);
    let pool = Math.max(0, potential - served);

    // Churn first (daily hazard from the monthly rate, quality-adjusted, clamped 0.4×–2×).
    for (const p of state.products) {
      if (p.customers[s] === 0) continue;
      const gap = p.quality - m.qualityExpectation;
      let churnBp = Math.round((seg.monthlyChurnBp * (10000 - (seg.churnQualitySensitivityBp * gap) / 100)) / 10000);
      churnBp = Math.round((churnBp * (10000 + modifierBp(state, 'churn', s))) / 10000);
      churnBp = Math.max(Math.round(seg.monthlyChurnBp * 0.4), Math.min(seg.monthlyChurnBp * 2, churnBp));
      if (p.status !== 'live') churnBp = 10000; // a withdrawn product loses everyone over a month
      const dailyPpm = Math.round(1_000_000 * (1 - Math.pow(1 - churnBp / 10000, 1 / DAYS_PER_MONTH)));
      p.churnCarryMilli[s] += Math.floor((p.customers[s] * 1000 * dailyPpm) / 1_000_000);
      const lost = Math.min(p.customers[s], Math.floor(p.churnCarryMilli[s] / 1000));
      p.churnCarryMilli[s] -= lost * 1000;
      p.customers[s] -= lost;
      p.lostThisMonth += lost;
      pool += lost;
    }
    if (live.length === 0 || pool === 0) continue;

    const flowMilli = Math.round((pool * 1000 * seg.monthlyProspectBp * (10000 + modifierBp(state, 'segment_demand', s))) / (10000 * 10000 * DAYS_PER_MONTH));
    const sens = (seg.priceSensitivityMilli * (10000 + modifierBp(state, 'price_sensitivity', s))) / 10000 / 1000;
    const weights = live.map((p) => {
      let u = -sens * Math.log(p.priceCents / seg.referencePriceCents) + ((seg.qualitySlopeMilli / 1000) * (p.quality - m.qualityExpectation)) / 100;
      if (m.firstLiveProductId === p.id && m.firstLiveDay !== null) {
        u += (fm.firstMoverUtilityMilli / 1000) * Math.max(0, 1 - (state.day - m.firstLiveDay) / fm.firstMoverDurationDays);
      }
      return (p.awarenessBp[s] / 10000) * Math.exp(u);
    });
    const w0 = (10000 - seg.baseConversionBp) / seg.baseConversionBp;
    const total = w0 + weights.reduce((n, w) => n + w, 0);
    let gainedTotal = 0;
    live.forEach((p, i) => {
      const ppm = Math.floor((weights[i]! / total) * 1_000_000);
      const company = companyById(state, p.companyId)!;
      const leadsPerDay = (flowMilli / 1000) * (p.awarenessBp[s] / 10000);
      const eff = salesEffectivenessBp(company, s, leadsPerDay);
      p.acquireCarryMilli[s] += Math.round((Math.round((flowMilli * ppm) / 1_000_000) * eff) / 10000);
      let gained = Math.floor(p.acquireCarryMilli[s] / 1000);
      gained = Math.min(gained, pool - gainedTotal);
      p.acquireCarryMilli[s] -= gained * 1000;
      p.customers[s] += gained;
      p.gainedThisMonth += gained;
      gainedTotal += gained;
    });
  }
}

// ---------------------------------------------------------------- monthly processes
function monthlyClose(state: SeasonState, company: Company): void {
  const id = company.id;
  const month = Math.floor(state.day / DAYS_PER_MONTH);
  const startOfPeriod = ((state.day - DAYS_PER_MONTH) * TICKS_PER_DAY) as Tick;

  // 1. Collect invoices that are due (bad debt written off), then bill the month just served.
  const due = company.pendingInvoices.filter((inv) => inv.dueDay <= state.day);
  company.pendingInvoices = company.pendingInvoices.filter((inv) => inv.dueDay > state.day);
  const badDebtExtra = modifierBp(state, 'bad_debt', null);
  for (const inv of due) {
    const lost = Math.round((inv.amountCents * Math.round((inv.badDebtBp * (10000 + badDebtExtra)) / 10000)) / 10000);
    const collected = inv.amountCents - lost;
    if (collected > 0)
      entry(state, 'AR_COLLECTION', 'Invoice collected', [line(id, ACCOUNTS.CASH.code, collected, 0), line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, 0, collected)]);
    if (lost > 0)
      entry(state, 'AR_WRITE_OFF', 'Unpaid invoice written off', [line(id, ACCOUNTS.BAD_DEBT.code, lost, 0), line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, 0, lost)]);
  }
  for (const p of productsOf(state, company)) {
    for (const s of SEGMENT_IDS) {
      const gross = p.customers[s] * p.priceCents;
      if (gross === 0) continue;
      const pay = segmentData(s).payment;
      const card = Math.round((gross * pay.cardShareBp) / 10000);
      const invoice = gross - card;
      if (card > 0) {
        const fee = Math.round((card * CARD_FEE_BP) / 10000);
        entry(state, 'SUBSCRIPTION_CARD_PAYMENT', `${p.name} card subscriptions (${s})`, [
          line(id, ACCOUNTS.CASH.code, card - fee, 0),
          line(id, ACCOUNTS.PAYMENT_PROCESSING_FEES.code, fee, 0),
          line(id, ACCOUNTS.SUBSCRIPTION_REVENUE.code, 0, card),
        ]);
      }
      if (invoice > 0) {
        entry(state, 'SUBSCRIPTION_INVOICE', `${p.name} invoices (${s})`, [
          line(id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code, invoice, 0),
          line(id, ACCOUNTS.SUBSCRIPTION_REVENUE.code, 0, invoice),
        ]);
        company.pendingInvoices.push({ amountCents: invoice, badDebtBp: pay.badDebtBp, dueDay: state.day + pay.invoiceTermDays });
      }
    }
  }

  // 2. Hosting: pay last month's supplier bill (accounts payable), accrue this month's.
  const apBalance = balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_PAYABLE.code);
  if (apBalance > 0 && cashOf(state, id) >= apBalance)
    entry(state, 'AP_PAYMENT', 'Hosting bill paid', [line(id, ACCOUNTS.ACCOUNTS_PAYABLE.code, apBalance, 0), line(id, ACCOUNTS.CASH.code, 0, apBalance)]);
  let hosting = 0;
  for (const p of productsOf(state, company))
    for (const s of SEGMENT_IDS) hosting += p.customers[s] * segmentData(s).hostingCostPerCustomerMonthlyCents;
  hosting = Math.round((hosting * (10000 + modifierBp(state, 'hosting_cost', null))) / 10000);
  if (hosting > 0)
    entry(state, 'HOSTING_ACCRUAL', 'Hosting', [line(id, ACCOUNTS.HOSTING_INFRASTRUCTURE.code, hosting, 0), line(id, ACCOUNTS.ACCOUNTS_PAYABLE.code, 0, hosting)]);

  // 3. Payroll: accrue the month, then pay everything owed if cash allows.
  let payrollOnTime = true;
  if (company.employees.length > 0) {
    const salaries = company.employees.reduce((n, e) => n + e.salaryCents, 0);
    const employer = company.employees.reduce((n, e) => n + Math.round((e.salaryCents * EMPLOYER_COSTS_BP) / 10000), 0);
    entry(state, 'PAYROLL_ACCRUAL', 'Payroll', [
      line(id, ACCOUNTS.SALARIES.code, salaries, 0),
      line(id, ACCOUNTS.EMPLOYER_PAYROLL_COSTS.code, employer, 0),
      line(id, ACCOUNTS.ACCRUED_PAYROLL.code, 0, salaries + employer),
    ]);
    const tools = company.employees.length * SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS;
    if (cashOf(state, id) >= tools)
      entry(state, 'SOFTWARE_TOOLS', 'Software and tools', [line(id, ACCOUNTS.SOFTWARE_TOOLS.code, tools, 0), line(id, ACCOUNTS.CASH.code, 0, tools)]);
  }
  const owed = balanceOf(state.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code);
  if (owed > 0) {
    if (cashOf(state, id) >= owed) {
      entry(state, 'PAYROLL_PAYMENT', 'Payroll paid', [line(id, ACCOUNTS.ACCRUED_PAYROLL.code, owed, 0), line(id, ACCOUNTS.CASH.code, 0, owed)]);
      company.payrollOverdueSinceDay = null;
    } else {
      payrollOnTime = false;
      company.payrollOverdueSinceDay ??= state.day;
      for (const e of company.employees) e.motivation = Math.max(0, e.motivation - 25);
      state.news.push({ day: state.day, text: `${company.name} could not pay its staff this month.` });
    }
  }

  // 4. Loan instalments: interest on the outstanding balance, then equal principal.
  for (const loan of company.loans) {
    const interest = Math.round((loan.outstandingCents * loan.annualRateBp) / (10000 * 12));
    const principal = Math.min(loan.outstandingCents, Math.ceil(loan.principalCents / loan.termMonths));
    if (cashOf(state, id) < interest + principal) {
      payrollOnTime = false;
      company.payrollOverdueSinceDay ??= state.day; // a missed instalment starts the same 60-day clock
      state.news.push({ day: state.day, text: `${company.name} missed a loan instalment.` });
      continue;
    }
    if (interest > 0)
      entry(state, 'INTEREST_EXPENSE', 'Loan interest', [line(id, ACCOUNTS.INTEREST_EXPENSE.code, interest, 0), line(id, ACCOUNTS.CASH.code, 0, interest)]);
    entry(state, 'LOAN_REPAYMENT', 'Loan principal', [line(id, ACCOUNTS.LOANS_PAYABLE.code, principal, 0), line(id, ACCOUNTS.CASH.code, 0, principal)]);
    loan.outstandingCents -= principal;
    loan.monthsPaid += 1;
  }
  company.loans = company.loans.filter((l) => l.outstandingCents > 0);

  // 5. Snapshot for KPIs and rankings.
  const is = incomeStatement(state.ledger, id, startOfPeriod, tickOf(state) - 1);
  let churned = 0;
  for (const p of productsOf(state, company)) {
    churned += p.lostThisMonth;
    p.gainedThisMonth = 0;
    p.lostThisMonth = 0;
  }
  company.history.push({
    month,
    mrrCents: mrrOf(state, company),
    revenueCents: is.revenueCents,
    operatingProfitCents: is.operatingProfitCents,
    cashCents: cashOf(state, id),
    customers: customersOf(state, company),
    churnedCustomers: churned,
    payrollPaidOnTime: payrollOnTime,
  });
}

function checkBankruptcy(state: SeasonState, company: Company): void {
  if (company.payrollOverdueSinceDay === null || state.day - company.payrollOverdueSinceDay < BANKRUPTCY_DAYS) return;
  company.status = 'bankrupt';
  company.employees = [];
  for (const p of productsOf(state, company)) {
    p.status = 'retired';
    p.marketingDailyCents = 0;
  }
  state.news.push({ day: state.day, text: `${company.name} went bankrupt.` });
}

const SALARY_CUT_MOTIVATION_HIT = 10;

/** Allowed monthly salary for a role: 80% of the market minimum to 150% of the market maximum. */
export function salaryBand(role: RoleId): { min: number; max: number; reference: number } {
  const r = catalog().roles.find((x) => x.id === role)!;
  return { min: Math.floor((r.salaryMonthlyMinCents * 8) / 10), max: Math.floor((r.salaryMonthlyMaxCents * 3) / 2), reference: Math.floor((r.salaryMonthlyMinCents + r.salaryMonthlyMaxCents) / 2) };
}

/** Motivation target: 70 at the market reference salary, ±4 points per 10% above or below, clamped 30–95. */
export function motivationTarget(e: Employee): number {
  const payBp = Math.floor((e.salaryCents * 10000) / salaryBand(e.role).reference);
  return Math.max(30, Math.min(95, 70 + Math.trunc((payBp - 10000) / 250)));
}

function motivationDrift(company: Company): void {
  for (const e of company.employees) {
    if (company.payrollOverdueSinceDay !== null) continue;
    const target = motivationTarget(e);
    if (e.motivation < target) e.motivation += 1;
    else if (e.motivation > target) e.motivation -= 1;
  }
}

/**
 * Advances the season by one day. Commands for the day must be applied before calling it.
 * Order: events, churn and acquisition, marketing and awareness, development, monthly close,
 * candidate pool, bankruptcy; at the last day the season ends.
 */
export function stepDay(state: SeasonState): void {
  if (state.status !== 'running') return;
  state.day += 1;
  withRng(state, (rng) => updateEvents(state, rng));
  runMarket(state);
  const active = state.companies.filter((c) => c.status === 'active');
  for (const c of active) {
    spendMarketing(state, c);
    developProducts(state, c);
    motivationDrift(c);
  }
  if (state.day % DAYS_PER_MONTH === 0) {
    for (const c of active) monthlyClose(state, c);
    for (const s of SEGMENT_IDS) {
      const seg = segmentData(s);
      const m = state.market[s];
      m.potentialCustomers += Math.round((m.potentialCustomers * Math.round(seg.potentialGrowthAnnualBp / 12)) / 10000);
      m.qualityExpectation += Math.round((seg.qualityExpectationDriftPerMonth * (10000 + modifierBp(state, 'quality_expectation', null))) / 10000);
    }
  }
  for (const c of active) {
    checkBankruptcy(state, c);
    c.offers = c.offers.filter((o) => o.expiresDay > state.day);
  }
  withRng(state, (rng) => refreshCandidates(state, rng));
  if (state.news.length > 200) state.news = state.news.slice(-200);
  if (state.day >= state.endDay) state.status = 'ended';
}

/**
 * AI competitors (AI_DESIGN.md). Rule-based, deterministic, no LLM. An agent reads the public
 * market and its own books, then submits ordinary commands through `applyCommand`, so every
 * AI decision passes the same validation as a human one.
 */
import type { SegmentId } from '../../../shared/constants/catalog-ids.ts';
import { SEGMENT_IDS } from '../../../shared/constants/catalog-ids.ts';
import { aiProfile, catalog, segmentData } from '../simulation/season/catalog.ts';
import type { AiProfileData } from '../simulation/season/catalog.ts';
import {
  applyCommand,
  cashOf,
  companyById,
  monthlyBurnOf,
  mrrOf,
  productsOf,
} from '../simulation/season/engine.ts';
import type { Command, CommandResult } from '../simulation/season/engine.ts';
import { OFFER_RESOLUTION_DAYS } from '../simulation/season/rules.ts';
import type { Company, Participant, Product, SeasonState } from '../simulation/season/state.ts';

/** Segments each profile starts in. The strategic entrepreneur adds the least crowded one to freelancers. */
const START_SEGMENTS: Record<string, SegmentId[]> = {
  growth_hacker: ['freelancers', 'small_business'],
  financial_manager: ['freelancers'],
  innovator: ['freelancers', 'small_business'],
  aggressive_competitor: ['freelancers'],
};

export interface AiDecisionLog {
  readonly day: number;
  readonly participantId: string;
  readonly command: Command;
  readonly result: CommandResult;
}

function submit(state: SeasonState, p: Participant, command: Command, log: AiDecisionLog[]): CommandResult {
  const result = applyCommand(state, p.id, command);
  log.push({ day: state.day, participantId: p.id, command, result });
  return result;
}

function leastCrowdedSegment(state: SeasonState, exclude?: SegmentId): SegmentId {
  let best: SegmentId = 'freelancers';
  let bestScore = -Infinity;
  for (const s of SEGMENT_IDS) {
    if (s === exclude) continue;
    if (segmentData(s).sales.requirement === 'required') continue; // needs a sales team first
    const rivals = state.products.filter((p) => p.status !== 'retired' && p.segments.includes(s)).length;
    const score = segmentData(s).potentialCustomers * segmentData(s).referencePriceCents / (1 + rivals);
    if (score > bestScore) {
      bestScore = score;
      best = s;
    }
  }
  return best;
}

function targetPrice(state: SeasonState, profile: AiProfileData, product: Product): number {
  const seg = segmentData(product.segments[0]!);
  let price = Math.round((seg.referencePriceCents * profile.pricingStanceBp) / 10000);
  const rivals = state.products.filter((p) => p.status === 'live' && p.companyId !== product.companyId && p.segments.includes(seg.id));
  if (rivals.length > 0 && profile.adaptivity >= 50) {
    const lowest = Math.min(...rivals.map((p) => p.priceCents));
    const avg = rivals.reduce((n, p) => n + p.priceCents, 0) / rivals.length;
    if (profile.id === 'aggressive_competitor') price = Math.max(Math.round(seg.referencePriceCents * 0.5), Math.round(lowest * 0.95));
    else price = Math.round((price + avg * (profile.pricingStanceBp / 10000)) / 2);
  }
  const rules = catalog().product;
  return Math.max(rules.minPriceCents, Math.min(rules.maxPriceCents, Math.round(price / 100) * 100));
}

/** Months of runway after adding `extraMonthly` of recurring cost, counting current MRR. */
function runwayMonths(state: SeasonState, company: Company, extraMonthly = 0): number {
  const net = monthlyBurnOf(state, company) + extraMonthly - mrrOf(state, company);
  if (net <= 0) return 99;
  return cashOf(state, company.id) / net;
}

/** Months of total payroll an AI keeps in the bank before it hires or spends cash on growth (a gross cushion, not net runway). */
function cashCushionMonths(profile: AiProfileData): number {
  return profile.minRunwayMonths / 4;
}

/** Monthly payroll with employer costs and tools, the cash a company must hold at the next close. */
function payrollNeed(company: Company): number {
  return company.employees.reduce((n, e) => n + Math.round(e.salaryCents * 1.3) + 8000, 0);
}

/**
 * Distress response (AI_DESIGN 8): while payroll or a loan instalment is overdue the AI stops every
 * discretionary outflow at once, so that cash goes to the arrears and the company can recover.
 */
function manageDistress(state: SeasonState, p: Participant, company: Company, log: AiDecisionLog[]): void {
  for (const prod of productsOf(state, company)) {
    if (prod.marketingDailyCents > 0) submit(state, p, { type: 'SET_MARKETING_BUDGET', productId: prod.id, dailyBudgetCents: 0 }, log);
  }
  if ((company.outsourcedMonthlyCents ?? 0) > 0) submit(state, p, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 0 }, log);
}

function manageTeam(state: SeasonState, p: Participant, profile: AiProfileData, company: Company, log: AiDecisionLog[]): void {
  const products = productsOf(state, company);
  // Financial difficulty: below the minimum runway, cut costs (marketing first, then staff).
  if (runwayMonths(state, company) < profile.minRunwayMonths) {
    for (const prod of products) if (prod.marketingDailyCents > 0) submit(state, p, { type: 'SET_MARKETING_BUDGET', productId: prod.id, dailyBudgetCents: Math.floor(prod.marketingDailyCents / 2) }, log);
    if (runwayMonths(state, company) < profile.minRunwayMonths / 2 && company.employees.length > 0) {
      const last = company.employees[company.employees.length - 1]!;
      submit(state, p, { type: 'FIRE_EMPLOYEE', employeeId: last.id }, log);
    }
    return;
  }
  // Growth: hire one person when runway stays comfortable after the hire.
  const devs = company.employees.filter((e) => e.role === 'developer').length;
  const marketers = company.employees.filter((e) => e.role === 'marketing_specialist').length;
  const sellers = company.employees.filter((e) => e.role === 'sales_manager').length;
  const needsSales = products.some((x) => x.segments.some((s) => segmentData(s).sales.requirement !== 'none'));
  const devShare = company.employees.length === 0 ? 10000 : (devs * 10000) / company.employees.length;
  let role: 'developer' | 'marketing_specialist' | 'sales_manager' = 'developer';
  if (devShare > profile.rdShareBp + 2000 && devs > 0) role = needsSales && sellers <= marketers ? 'sales_manager' : 'marketing_specialist';
  // One offer at a time: wait for the candidate's answer before bidding again.
  if (state.hireOffers.some((o) => o.companyId === company.id && o.status === 'pending')) return;
  const pool = state.candidates.filter((c) => c.role === role && c.availableUntilDay > state.day + OFFER_RESOLUTION_DAYS);
  if (pool.length === 0) return;
  // Innovators prefer skill, financial managers price, others value for money.
  const scored = pool.map((c) => ({ c, score: profile.id === 'innovator' ? c.skill : profile.id === 'financial_manager' ? -c.askingSalaryCents : (c.skill * 100000) / c.askingSalaryCents }));
  scored.sort((a, b) => b.score - a.score || a.c.id.localeCompare(b.c.id));
  const pick = scored[0]!.c;
  // Aggressive hirers bid above the asking salary and win more races; careful ones bid a little under it.
  const salary = Math.round((pick.askingSalaryCents * (10000 + (profile.hiringAggressiveness - 50) * 20)) / 10000 / 1000) * 1000;
  const extra = Math.round(salary * 1.3) + 8000;
  const margin = 3 + (100 - profile.hiringAggressiveness) / 20;
  const cushion = payrollNeed(company) * cashCushionMonths(profile) + salary * 3;
  if (runwayMonths(state, company, extra) >= profile.minRunwayMonths + margin && cashOf(state, company.id) > cushion) {
    submit(state, p, { type: 'MAKE_HIRE_OFFER', candidateId: pick.id, salaryCents: salary }, log);
  }
}

function manageMarketing(state: SeasonState, p: Participant, profile: AiProfileData, company: Company, log: AiDecisionLog[]): void {
  const cash = cashOf(state, company.id);
  const mrr = mrrOf(state, company);
  for (const prod of productsOf(state, company)) {
    // Budget: a share of revenue, plus a risk-scaled slice of spare cash above the runway floor.
    const floor = monthlyBurnOf(state, company) * profile.minRunwayMonths;
    const spare = Math.max(0, cash - floor);
    const fromCash = Math.floor((spare * Math.max(50, profile.riskTolerance)) / 100 / 60);
    const fromRevenue = Math.floor((mrr * profile.maxMarketingShareOfRevenueBp) / 10000 / 30);
    let budget = Math.min(500_000, Math.max(fromRevenue, fromCash));
    if (prod.status !== 'live' && prod.quality < 100) budget = 0; // no buzz before a product exists
    budget = Math.floor(budget / 100) * 100;
    if (Math.abs(budget - prod.marketingDailyCents) >= 500 || (budget === 0 && prod.marketingDailyCents > 0)) {
      submit(state, p, { type: 'SET_MARKETING_BUDGET', productId: prod.id, dailyBudgetCents: budget }, log);
    }
  }
}

/** Raises equity when growth needs fuel; accepts only offers that keep the founder in control. */
function manageFinancing(state: SeasonState, p: Participant, profile: AiProfileData, company: Company, log: AiDecisionLog[]): void {
  for (const offer of company.offers) {
    const accept = offer.stakeBp <= 1500 + profile.financingAppetite * 15;
    submit(state, p, { type: accept ? 'ACCEPT_OFFER' : 'DECLINE_OFFER', offerId: offer.id }, log);
  }
  if (profile.financingAppetite < 50 || state.day % 28 !== 0) return;
  if (!productsOf(state, company).some((x) => x.status === 'live')) return;
  if (runwayMonths(state, company) > profile.minRunwayMonths + 6) return;
  if (company.founderStakeBp < 6000) return; // never give away control
  if (cashOf(state, company.id) > monthlyBurnOf(state, company) * 6) return;
  const mrr = mrrOf(state, company);
  const request = mrr >= 500_000 ? { archetypeId: 'seed_fund', amountCents: 25_000_000 } : { archetypeId: 'business_angel', amountCents: 2_500_000 };
  submit(state, p, { type: 'REQUEST_FINANCING', ...request }, log);
}

/** One AI review: called by the season runner once a day; each agent acts every 7 days. */
/** Innovators buy extra development from an agency while their runway allows it; everyone cuts it when cash runs short. */
function manageOutsourcing(state: SeasonState, p: Participant, profile: AiProfileData, company: Company, log: AiDecisionLog[]): void {
  const current = company.outsourcedMonthlyCents ?? 0;
  const runway = runwayMonths(state, company);
  let target = current;
  if (runway < profile.minRunwayMonths) target = 0;
  else if (profile.id === 'innovator' && runwayMonths(state, company, 300_000 - current) >= profile.minRunwayMonths + 3) target = 300_000;
  if (target !== current) submit(state, p, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: target }, log);
}

export function runAiAgents(state: SeasonState, log: AiDecisionLog[] = []): AiDecisionLog[] {
  state.participants.forEach((p, index) => {
    if (p.kind !== 'ai' || p.aiProfileId === null) return;
    // Daily reflex: overdue payroll stops all discretionary spending the same day.
    const own = p.companyId === null ? undefined : companyById(state, p.companyId);
    if (own !== undefined && own.status === 'active' && own.payrollOverdueSinceDay !== null) manageDistress(state, p, own, log);
    if ((state.day + index) % 7 !== 0) return;
    const profile = aiProfile(p.aiProfileId);
    if (p.companyId === null) {
      submit(state, p, { type: 'CREATE_COMPANY', name: p.aiCompanyName ?? `${p.name} Ltd`, contributionCents: 900_000 }, log);
      return;
    }
    const company = companyById(state, p.companyId);
    if (company === undefined || company.status !== 'active') return;
    if (company.payrollOverdueSinceDay !== null) return; // in distress: no hiring, marketing or outsourcing until arrears are paid
    const products = productsOf(state, company);
    if (products.length === 0) {
      // The strategic entrepreneur secures the self-serve freelancer base and adds the most attractive
      // other segment it can sell to without a sales team (balancing pass, night of 22/11).
      const extra = leastCrowdedSegment(state, 'freelancers');
      const segments = START_SEGMENTS[profile.id] ?? (extra === 'freelancers' ? ['freelancers'] : ['freelancers', extra]);
      const seg = segmentData(segments[0]!);
      submit(state, p, {
        type: 'CREATE_PRODUCT',
        name: `${company.name} ${seg.id === 'freelancers' ? 'Solo' : 'Team'}`,
        segments,
        priceCents: Math.round((seg.referencePriceCents * profile.pricingStanceBp) / 10000 / 100) * 100,
      }, log);
      return;
    }
    for (const prod of products) {
      if (prod.status === 'in_development' && prod.quality >= catalog().product.launchThresholdQualityPoints) {
        submit(state, p, { type: 'LAUNCH_PRODUCT', productId: prod.id }, log);
      }
      const price = targetPrice(state, profile, prod);
      if (price !== prod.priceCents) submit(state, p, { type: 'SET_PRODUCT_PRICE', productId: prod.id, priceCents: price }, log);
    }
    manageMarketing(state, p, profile, company, log);
    manageTeam(state, p, profile, company, log);
    manageFinancing(state, p, profile, company, log);
    manageOutsourcing(state, p, profile, company, log);
  });
  return log;
}

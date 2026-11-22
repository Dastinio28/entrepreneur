/**
 * Scripted benchmark players for calibration (ECONOMY_RULES 28.2). Each policy drives ONE human
 * participant through the real command pipeline (`applyCommand`), exactly as a client would:
 * - idle       founds the company, creates and launches a product, makes two hires, then stops acting;
 * - competent  launches within month 3, prices at reference, spends 12% of revenue on marketing, adds
 *              one developer per EUR 5,000 MRR, a sales manager once small business is targeted, and
 *              takes a loan when runway drops under 4 months;
 * - top        competent plus a second product, heavier marketing and outsourced development.
 */
import { applyCommand, cashOf, companyById, monthlyBurnOf, mrrOf, productsOf, salaryBand } from '../server/src/simulation/season/engine.ts';
import { segmentData, catalog } from '../server/src/simulation/season/catalog.ts';
import type { Command } from '../server/src/simulation/season/engine.ts';
import type { Candidate, Company, SeasonState } from '../server/src/simulation/season/state.ts';
import { SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS } from '../server/src/simulation/season/rules.ts';

export const POLICY_NAMES = ['idle', 'competent', 'top'] as const;
export type PolicyName = (typeof POLICY_NAMES)[number];

export interface Bot {
  readonly name: PolicyName;
  /** Called once per game day, before the AI agents and the day step. */
  act(state: SeasonState): void;
}

function bestValue(state: SeasonState, role: Candidate['role']): Candidate | undefined {
  const pool = state.candidates.filter((c) => c.role === role && c.availableUntilDay > state.day + 4);
  // The best skill per euro, which is what a careful human does with a list of candidates.
  return [...pool].sort((a, b) => (b.skill * 100000) / b.askingSalaryCents - (a.skill * 100000) / a.askingSalaryCents || a.id.localeCompare(b.id))[0];
}

/** Knobs of the managed policies (`competent` and `top` share one decision routine and differ only here). */
export interface ManagedParams {
  /** Ask investors when the runway falls under this many months (0 = never raise money). */
  raiseRunwayMonths: number;
  /** Share of MRR and of the cash above the floor spent on marketing each month. */
  marketingRevenueShare: number;
  marketingCashShare: number;
  /** Months of fixed costs kept in the bank before spending cash on marketing. */
  cashFloorMonths: number;
  /** Developers: base + one per `devPerMrr` of MRR (+ `devWhenB` with the medium product), at most `devMax`. */
  devBase: number;
  devPerMrr: number;
  devWhenB: number;
  devMax: number;
  /** Sales managers for the medium business product: base + one per `mediumPerSeller` customers, at most `sellersMax`. */
  sellersBase: number;
  mediumPerSeller: number;
  sellersMax: number;
  /** The medium business product opens once MRR and cash allow it (a huge MRR threshold disables it). */
  startBMrr: number;
  startBCashMonths: number;
  startBCash: number;
  bPriceFactor: number;
  /** A hire needs at least this many months of runway left after it. */
  hireMonths: number;
  /** Sales managers pay for themselves within months, so they are hired against a shorter runway than other staff. */
  sellerRunwayMonths: number;
  /** Offer premium over the asking salary, in bp. */
  premiumBp: number;
  /** Marketing per product is capped at this multiple of the segment's half-saturation spend. */
  capFactor: number;
  /** 1 = buys outsourced development while the runway is long. */
  outsource: number;
  maxPending: number;
}

export const POLICY_PARAMS: Record<'competent' | 'top', ManagedParams> = {
  // A careful newcomer: one freelancer product, modest marketing from revenue, a developer or two, no outside money.
  competent: {
    raiseRunwayMonths: 0,
    marketingRevenueShare: 0.12,
    marketingCashShare: 0.1,
    cashFloorMonths: 5,
    devBase: 1,
    devPerMrr: 500_000,
    devWhenB: 0,
    devMax: 2,
    sellersBase: 0,
    mediumPerSeller: 30,
    sellersMax: 0,
    startBMrr: Number.MAX_SAFE_INTEGER,
    startBCashMonths: 4,
    startBCash: 1_500_000,
    bPriceFactor: 0.85,
    hireMonths: 6,
    sellerRunwayMonths: 6,
    premiumBp: 600,
    capFactor: 0.3,
    outsource: 0,
    maxPending: 2,
  },
  // An excellent player: funds growth with investors, builds a medium business product with a sales team.
  top: {
    raiseRunwayMonths: 9,
    marketingRevenueShare: 0.35,
    marketingCashShare: 0.5,
    cashFloorMonths: 5,
    devBase: 1,
    devPerMrr: 250_000,
    devWhenB: 2,
    devMax: 7,
    sellersBase: 2,
    mediumPerSeller: 30,
    sellersMax: 6,
    startBMrr: 250_000,
    startBCashMonths: 4,
    startBCash: 1_500_000,
    bPriceFactor: 0.85,
    hireMonths: 6,
    sellerRunwayMonths: 6,
    premiumBp: 600,
    capFactor: 1,
    outsource: 0,
    maxPending: 2,
  },
};

class ScriptedBot implements Bot {
  readonly name: PolicyName;
  private readonly participantId: string;
  private productA = '';
  private productB = '';

  constructor(name: PolicyName, participantId: string) {
    this.name = name;
    this.participantId = participantId;
  }

  private run(state: SeasonState, command: Command) {
    return applyCommand(state, this.participantId, command);
  }

  private company(state: SeasonState): Company | undefined {
    const p = state.participants.find((x) => x.id === this.participantId);
    return p?.companyId ? companyById(state, p.companyId) : undefined;
  }

  private offer(state: SeasonState, role: Candidate['role'], premiumBp = 300): boolean {
    const company = this.company(state);
    if (company === undefined) return false;
    const pick = bestValue(state, role);
    if (pick === undefined) return false;
    const band = salaryBand(role);
    const salary = Math.min(band.max, Math.max(band.min, Math.round((pick.askingSalaryCents * (10000 + premiumBp)) / 10000 / 1000) * 1000));
    return this.run(state, { type: 'MAKE_HIRE_OFFER', candidateId: pick.id, salaryCents: salary }).ok;
  }

  private count(state: SeasonState, company: Company, role: Candidate['role']): number {
    const pending = state.hireOffers.filter((o) => o.companyId === company.id && o.status === 'pending' && o.role === role).length;
    return company.employees.filter((e) => e.role === role).length + pending;
  }

  act(state: SeasonState): void {
    if (state.status !== 'running') return;
    const participant = state.participants.find((x) => x.id === this.participantId)!;
    if (participant.companyId === null) {
      if (state.day < 1) return;
      this.run(state, { type: 'CREATE_COMPANY', name: `${this.name} bot`, contributionCents: 900_000 });
      return;
    }
    const company = this.company(state)!;
    if (company.status !== 'active') return;
    const products = productsOf(state, company);
    if (products.length === 0 && this.productA === '') {
      const r = this.run(state, { type: 'CREATE_PRODUCT', name: 'Bot Solo', segments: ['freelancers'], priceCents: Math.round((segmentData('freelancers').referencePriceCents * (this.name === 'top' ? 0.9 : 1)) / 100) * 100 });
      if (r.ok && r.id) this.productA = r.id;
      return;
    }
    const a = products.find((p) => p.id === this.productA);
    if (a !== undefined && a.status === 'in_development' && a.quality >= catalog().product.launchThresholdQualityPoints) {
      this.run(state, { type: 'LAUNCH_PRODUCT', productId: a.id });
    }
    if (this.name === 'idle') return this.idleAct(state, company);
    if ((state.day + 3) % 7 !== 0) return;
    this.managed(state, company);
  }

  /**
   * The strong player: a freelancer product first, then (once the first one carries the team) a second
   * product for medium businesses, the segment the AI never contests, with a sales team that grows with
   * the pipeline. It raises money when the runway shortens and puts nearly all of it into marketing and
   * developers while keeping a cash floor, because the first-year bottleneck is cash, not demand.
   */
  private managed(state: SeasonState, company: Company): void {
    const P = POLICY_PARAMS[this.name as 'competent' | 'top'];
    const mrr = mrrOf(state, company);
    const cash = cashOf(state, company.id);
    const all = productsOf(state, company);
    const live = all.filter((p) => p.status === 'live');
    const burn = monthlyBurnOf(state, company);
    const instalments = company.loans.reduce((n, l) => n + Math.ceil(l.principalCents / l.termMonths) + Math.round((l.outstandingCents * l.annualRateBp) / 120000), 0);
    const net = burn + instalments - mrr;
    const runway = net > 0 ? cash / net : 99;
    const payroll = company.employees.reduce((n, e) => n + e.salaryCents * 1.3 + SOFTWARE_TOOLS_PER_EMPLOYEE_CENTS, 0);
    const fixed = payroll + instalments;

    // Funding: accept reasonable offers, ask for the largest round an investor will give while runway is short.
    for (const offer of company.offers) this.run(state, { type: offer.stakeBp <= 3500 ? 'ACCEPT_OFFER' : 'DECLINE_OFFER', offerId: offer.id });
    if (live.length > 0 && company.offers.length === 0 && company.founderStakeBp > 4500 && runway < P.raiseRunwayMonths) {
      for (const [id, min, max] of [['growth_fund', 200_000_000, 1_000_000_000], ['seed_fund', 25_000_000, 150_000_000], ['business_angel', 2_500_000, 15_000_000]] as const) {
        let done = false;
        for (const f of [1, 0.7, 0.5, 0.35, 0.2, 0.1, 0]) {
          const amount = Math.max(min, Math.round((max * f) / 100_000) * 100_000);
          if (this.run(state, { type: 'REQUEST_FINANCING', archetypeId: id, amountCents: amount }).ok) {
            done = true;
            break;
          }
        }
        if (done) break;
      }
    }
    if (runway < 3 && mrr >= 100_000 && company.loans.length === 0) this.run(state, { type: 'REQUEST_LOAN', amountCents: Math.min(10_000_000, Math.floor(mrr * 5)) });

    // Marketing: half of revenue plus a slice of the cash above a three-month fixed-cost floor, split by product.
    const spare = Math.max(0, cash - fixed * P.cashFloorMonths - burn * 0.5);
    const dailyPool = Math.floor((mrr * P.marketingRevenueShare + spare * P.marketingCashShare) / 30 / 100) * 100;
    const weights = live.map((p) => (p.id === this.productB ? 1.2 : 1));
    const totalWeight = weights.reduce((n, w) => n + w, 0) || 1;
    live.forEach((p, i) => {
      // Past about 1.5x the half-saturation spend an extra euro buys almost no awareness (ECONOMY_RULES 14.2).
      const cap = Math.round((segmentData(p.segments[0]!).awareness.halfSaturationDailySpendCents * P.capFactor) / 100) * 100;
      let budget = Math.min(cap, Math.floor((dailyPool * weights[i]!) / totalWeight / 100) * 100);
      if (runway < 1.5) budget = Math.floor(budget / 2 / 100) * 100;
      budget = Math.max(budget, runway > 3 ? 3_000 : 0);
      if (Math.abs(budget - p.marketingDailyCents) >= 500) this.run(state, { type: 'SET_MARKETING_BUDGET', productId: p.id, dailyBudgetCents: Math.min(500_000, budget) });
    });

    // Team: developers first, then marketers, then a sales team once the medium business product exists.
    const pendingCount = state.hireOffers.filter((o) => o.companyId === company.id && o.status === 'pending').length;
    const devs = this.count(state, company, 'developer');
    const sellers = this.count(state, company, 'sales_manager');
    const marketers = this.count(state, company, 'marketing_specialist');
    const mediumCustomers = state.products.filter((p) => p.companyId === company.id).reduce((n, p) => n + p.customers.medium_business, 0);
    const devTarget = Math.min(P.devMax, P.devBase + Math.ceil(mrr / P.devPerMrr) + (this.productB !== '' ? P.devWhenB : 0));
    const sellerTarget = this.productB === '' ? 0 : Math.min(P.sellersMax, P.sellersBase + Math.floor(mediumCustomers / P.mediumPerSeller));
    let committed = 0;
    const afford = (extra: number, months: number, cushion: number) => cash > (payroll + (committed + extra) * 1.3) * cushion && (net + (committed + extra) * 1.3 <= 0 || cash / (net + (committed + extra) * 1.3) >= months);
    let offers = pendingCount;
    const hire = (role: Candidate['role'], monthly: number) => {
      const seller = role === 'sales_manager';
      if (offers >= P.maxPending || !afford(monthly, seller ? P.sellerRunwayMonths : P.hireMonths, seller ? 1.5 : 3)) return false;
      if (!this.offer(state, role, P.premiumBp)) return false;
      committed += monthly;
      offers++;
      return true;
    };
    if (live.length > 0) {
      let sellersLeft = sellerTarget - sellers;
      let devsLeft = devTarget - devs;
      while (sellersLeft > 0 && hire('sales_manager', 400_000)) sellersLeft--;
      while (devsLeft > 0 && hire('developer', 350_000)) devsLeft--;
      if (marketers < Math.floor(mrr / 1_000_000)) hire('marketing_specialist', 300_000);
    }

    // Second product for medium businesses: once the freelancer product is established and the runway is safe.
    if (this.productB === '' && live.length > 0 && mrr >= P.startBMrr && cash > fixed * P.startBCashMonths + P.startBCash) {
      const ref = segmentData('medium_business').referencePriceCents;
      const r = this.run(state, { type: 'CREATE_PRODUCT', name: 'Bot Enterprise', segments: ['medium_business'], priceCents: Math.round((ref * P.bPriceFactor) / 100) * 100 });
      if (r.ok && r.id) this.productB = r.id;
    }
    const b = all.find((p) => p.id === this.productB);
    if (b !== undefined && b.status === 'in_development' && b.quality >= catalog().product.launchThresholdQualityPoints) this.run(state, { type: 'LAUNCH_PRODUCT', productId: b.id });
    if (P.outsource > 0 && runway > 8 && (company.outsourcedMonthlyCents ?? 0) === 0 && state.day < 500) this.run(state, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 300_000 });
    if (runway < 4 && (company.outsourcedMonthlyCents ?? 0) > 0) this.run(state, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 0 });
  }

  /** The idle player hires two people and sets a modest budget once, then never touches the game again. */
  private idleAct(state: SeasonState, company: Company): void {
    if (state.day === 10 || state.day === 17) this.offer(state, 'developer');
    if (state.day === 20) {
      const a = productsOf(state, company).find((p) => p.id === this.productA);
      if (a) this.run(state, { type: 'SET_MARKETING_BUDGET', productId: a.id, dailyBudgetCents: 3_000 });
    }
  }

}

export function createBot(name: PolicyName, participantId: string): Bot {
  return new ScriptedBot(name, participantId);
}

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

  /** The idle player hires two people and sets a modest budget once, then never touches the game again. */
  private idleAct(state: SeasonState, company: Company): void {
    if (state.day === 10 || state.day === 17) this.offer(state, 'developer');
    if (state.day === 20) {
      const a = productsOf(state, company).find((p) => p.id === this.productA);
      if (a) this.run(state, { type: 'SET_MARKETING_BUDGET', productId: a.id, dailyBudgetCents: 3_000 });
    }
  }

  private managed(state: SeasonState, company: Company): void {
    const top = this.name === 'top';
    const mrr = mrrOf(state, company);
    const cash = cashOf(state, company.id);
    const live = productsOf(state, company).filter((p) => p.status === 'live');
    const burn = monthlyBurnOf(state, company);
    const runway = burn - mrr > 0 ? cash / (burn - mrr) : 99;

    // Marketing: 12% of revenue (20% for the top policy), with a small launch budget before revenue exists.
    for (const p of live) {
      const share = top ? 0.45 : 0.12;
      const perProduct = mrr / Math.max(1, live.length);
      let budget = Math.floor((perProduct * share) / 30 / 100) * 100;
      // Bootstrapping: before revenue can pay for marketing, a founder spends a slice of the cash pile on it.
      if (mrr < 400_000) budget = Math.max(budget, Math.min(top ? 15_000 : 8_000, Math.floor(cash / 70 / 100) * 100));
      if (runway > 5) budget = Math.max(budget, 4_000); // every live product keeps a floor of EUR 40 a day
      if (runway < 2) budget = Math.floor(budget / 2 / 100) * 100;
      if (Math.abs(budget - p.marketingDailyCents) >= 300) this.run(state, { type: 'SET_MARKETING_BUDGET', productId: p.id, dailyBudgetCents: Math.min(500_000, budget) });
    }

    // Team: one developer per EUR 5,000 of MRR (one per EUR 4,000 for the top policy), at least one once revenue
    // exists. One hire at a time, and only when the runway after the hire stays at six months or more.
    const devTarget = Math.max(1, Math.ceil(mrr / (top ? 300_000 : 500_000)));
    const pending = state.hireOffers.some((o) => o.companyId === company.id && o.status === 'pending');
    const instalments = company.loans.reduce((n, l) => n + Math.ceil(l.principalCents / l.termMonths) + Math.round((l.outstandingCents * l.annualRateBp) / 120000), 0);
    const payroll = company.employees.reduce((n, e) => n + e.salaryCents * 1.3, 0);
    const afford = (extra: number) => cash > (payroll + extra * 1.3) * 3 && (burn + instalments + extra * 1.3 - mrr <= 0 || cash / (burn + instalments + extra * 1.3 - mrr) >= 6);
    if (!pending && this.count(state, company, 'developer') < devTarget && mrr >= 100_000 && afford(350_000)) this.offer(state, 'developer');
    else if (!pending && live.length > 0 && this.count(state, company, 'marketing_specialist') < Math.floor(mrr / 1_500_000) && afford(300_000)) this.offer(state, 'marketing_specialist');

    // Second product for small business, with a sales manager, once the first one is established.
    if (this.productB === '' && live.length > 0 && mrr >= (top ? 150_000 : 300_000) && live.length + (productsOf(state, company).length - live.length) < 2) {
      const r = this.run(state, { type: 'CREATE_PRODUCT', name: 'Bot Team', segments: ['small_business'], priceCents: segmentData('small_business').referencePriceCents });
      if (r.ok && r.id) this.productB = r.id;
    }
    const b = productsOf(state, company).find((p) => p.id === this.productB);
    if (b !== undefined && b.status === 'in_development' && b.quality >= catalog().product.launchThresholdQualityPoints) this.run(state, { type: 'LAUNCH_PRODUCT', productId: b.id });
    // Top policy buys extra development from an agency while runway allows it.
    if (top && runway > 8 && (company.outsourcedMonthlyCents ?? 0) === 0 && state.day < 400) this.run(state, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 300_000 });
    if (top && runway < 5 && (company.outsourcedMonthlyCents ?? 0) > 0) this.run(state, { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 0 });

    // Funding: a bank loan when runway is under four months and there is revenue to lend against.
    if (runway < 2.5 && mrr >= 100_000 && company.loans.length === 0) this.run(state, { type: 'REQUEST_LOAN', amountCents: Math.min(10_000_000, Math.floor(mrr * 4)) });
    for (const offer of company.offers) this.run(state, { type: offer.stakeBp <= 2000 ? 'ACCEPT_OFFER' : 'DECLINE_OFFER', offerId: offer.id });
    if (top && state.day % 56 === 3 && live.length > 0 && company.founderStakeBp > 6500 && runway < 8) this.run(state, { type: 'REQUEST_FINANCING', archetypeId: mrr >= 500_000 ? 'seed_fund' : 'business_angel', amountCents: mrr >= 500_000 ? 25_000_000 : 2_500_000 });
  }
}

export function createBot(name: PolicyName, participantId: string): Bot {
  return new ScriptedBot(name, participantId);
}

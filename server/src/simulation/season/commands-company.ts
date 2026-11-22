/**
 * Company and product commands: found the company, top up capital, create / price / launch a
 * product, set the marketing budget.
 */
import { capitalContributionDraft, incorporationFeeDraft } from '../finance/entries.ts';
import { registerEntity } from '../finance/ledger.ts';
import { catalog } from './catalog.ts';
import { fail } from './command-types.ts';
import type { Command, CommandResult } from './command-types.ts';
import { newId, post, tickOf } from './helpers.ts';
import { cashOf, productsOf } from './queries.ts';
import { INCORPORATION_FEE_CENTS, MAX_MARKETING_DAILY_CENTS } from './rules.ts';
import type { Company, Participant, Product, SeasonState } from './state.ts';
import { segmentMap } from './state.ts';

type Of<T extends Command['type']> = Extract<Command, { type: T }>;

function ownProduct(state: SeasonState, company: Company, productId: string): Product | undefined {
  return state.products.find((p) => p.id === productId && p.companyId === company.id && p.status !== 'retired');
}

export function createCompany(state: SeasonState, participant: Participant, cmd: Of<'CREATE_COMPANY'>): CommandResult {
  if (participant.companyId !== null) return fail('ALREADY_FOUNDED', 'You already run a company this season');
  const personCash = cashOf(state, participant.personEntityId);
  if (cmd.contributionCents < INCORPORATION_FEE_CENTS + 100) return fail('TOO_LOW', `Contribution must cover the €${INCORPORATION_FEE_CENTS / 100} incorporation fee`);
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

export function topUpCapital(state: SeasonState, participant: Participant, company: Company, cmd: Of<'TOP_UP_CAPITAL'>): CommandResult {
  if (cmd.amountCents <= 0) return fail('INVALID', 'Amount must be positive');
  if (cmd.amountCents > cashOf(state, participant.personEntityId)) return fail('INSUFFICIENT_PERSONAL_FUNDS', 'Not enough personal cash');
  post(state, capitalContributionDraft(participant.personEntityId, company.id, tickOf(state), cmd.amountCents, null));
  return { ok: true };
}

export function createProduct(state: SeasonState, company: Company, cmd: Of<'CREATE_PRODUCT'>): CommandResult {
  const product = catalog().product;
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

export function setProductPrice(state: SeasonState, company: Company, cmd: Of<'SET_PRODUCT_PRICE'>): CommandResult {
  const product = catalog().product;
  const p = ownProduct(state, company, cmd.productId);
  if (p === undefined) return fail('UNKNOWN_PRODUCT', 'Not your product');
  if (cmd.priceCents < product.minPriceCents || cmd.priceCents > product.maxPriceCents) return fail('PRICE_RANGE', 'Price out of range');
  p.priceCents = cmd.priceCents;
  return { ok: true };
}

export function launchProduct(state: SeasonState, company: Company, cmd: Of<'LAUNCH_PRODUCT'>): CommandResult {
  const product = catalog().product;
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

export function setMarketingBudget(state: SeasonState, company: Company, cmd: Of<'SET_MARKETING_BUDGET'>): CommandResult {
  const p = ownProduct(state, company, cmd.productId);
  if (p === undefined) return fail('UNKNOWN_PRODUCT', 'Not your product');
  if (cmd.dailyBudgetCents < 0 || cmd.dailyBudgetCents > MAX_MARKETING_DAILY_CENTS) return fail('BUDGET_RANGE', 'Budget must be between €0 and €5,000 per day');
  p.marketingDailyCents = cmd.dailyBudgetCents;
  return { ok: true };
}

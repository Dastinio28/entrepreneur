import { describe, expect, it } from 'vitest';
import { ACCOUNTS } from '../../shared/constants/accounts.ts';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import type { AiDecisionLog } from '../../server/src/ai/agent.ts';
import { balanceOf, trialBalance } from '../../server/src/simulation/finance/ledger.ts';
import { incomeStatement } from '../../server/src/simulation/finance/statements.ts';
import {
  STARTING_CAPITAL_CENTS,
  applyCommand,
  cashOf,
  companyById,
  createSeason,
  stepDay,
} from '../../server/src/simulation/season/engine.ts';
import { computeRankings } from '../../server/src/simulation/season/ranking.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { serializeLegacySeason as serializeSeason } from '../../server/src/persistence/legacy-json.ts';
import { recoverSeason, SeasonStore } from '../../server/src/persistence/season-store.ts';

function runToEnd(state: SeasonState, log: AiDecisionLog[] = []): AiDecisionLog[] {
  while (state.status === 'running') {
    runAiAgents(state, log);
    stepDay(state);
  }
  return log;
}

function soloSeason(): SeasonState {
  return createSeason({ seasonId: 's1', seed: 'unit', humans: [{ id: 'h1', name: 'Dana' }], capacity: 1, lengthDays: 360 });
}

describe('season creation', () => {
  it('fills empty seats with AI and endows everyone with €10,000 of personal cash', () => {
    const s = createSeason({ seasonId: 's', seed: 'x', humans: [{ id: 'h1', name: 'A' }, { id: 'h2', name: 'B' }, { id: 'h3', name: 'C' }] });
    expect(s.participants).toHaveLength(8);
    expect(s.participants.filter((p) => p.kind === 'ai')).toHaveLength(5);
    expect(new Set(s.participants.filter((p) => p.kind === 'ai').map((p) => p.aiProfileId)).size).toBe(5);
    for (const p of s.participants) expect(cashOf(s, p.personEntityId)).toBe(STARTING_CAPITAL_CENTS);
  });

  it('rejects more humans than seats and duplicate ids', () => {
    expect(() => createSeason({ seasonId: 's', seed: 'x', humans: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], capacity: 1 })).toThrow();
    expect(() => createSeason({ seasonId: 's', seed: 'x', humans: [{ id: 'a', name: 'A' }, { id: 'a', name: 'B' }] })).toThrow();
  });
});

describe('commands', () => {
  it('creates a company: capital contribution and incorporation fee keep personal and company money separate', () => {
    const s = soloSeason();
    const r = applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Acme Cloud', contributionCents: 800_000 });
    expect(r.ok).toBe(true);
    const company = companyById(s, s.participants[0]!.companyId!)!;
    expect(cashOf(s, 'person_h1')).toBe(200_000);
    expect(cashOf(s, company.id)).toBe(800_000 - 25_000);
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.SHARE_CAPITAL.code)).toBe(800_000);
    expect(trialBalance(s.ledger, company.id).isBalanced).toBe(true);
  });

  it('refuses invalid or unauthorized commands without changing state', () => {
    const s = soloSeason();
    const before = s.ledger.entryCount;
    expect(applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'X', contributionCents: 5 }).ok).toBe(false);
    expect(applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Rich', contributionCents: 2_000_000 })).toMatchObject({ code: 'INSUFFICIENT_PERSONAL_FUNDS' });
    expect(applyCommand(s, 'h1', { type: 'SET_CASH', amount: 1e9 })).toMatchObject({ code: 'UNKNOWN_COMMAND' });
    expect(applyCommand(s, 'intruder', { type: 'CREATE_COMPANY', name: 'Evil', contributionCents: 100_000 })).toMatchObject({ code: 'UNKNOWN_PARTICIPANT' });
    expect(applyCommand(s, 'h1', { type: 'CREATE_PRODUCT', name: 'Pad', segments: ['freelancers'], priceCents: 100 })).toMatchObject({ code: 'NO_COMPANY' });
    expect(applyCommand(s, 'h1', null)).toMatchObject({ ok: false });
    expect(s.ledger.entryCount).toBe(before);
  });

  it('cannot launch before quality 150, nor touch another company product', () => {
    const s = createSeason({ seasonId: 's', seed: 'x', humans: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], capacity: 2 });
    applyCommand(s, 'a', { type: 'CREATE_COMPANY', name: 'Alpha', contributionCents: 500_000 });
    applyCommand(s, 'b', { type: 'CREATE_COMPANY', name: 'Beta', contributionCents: 500_000 });
    const created = applyCommand(s, 'a', { type: 'CREATE_PRODUCT', name: 'Alpha App', segments: ['freelancers'], priceCents: 1900 });
    const productId = (created as { id: string }).id;
    expect(applyCommand(s, 'a', { type: 'LAUNCH_PRODUCT', productId })).toMatchObject({ code: 'QUALITY_TOO_LOW' });
    expect(applyCommand(s, 'b', { type: 'SET_PRODUCT_PRICE', productId, priceCents: 100 })).toMatchObject({ code: 'UNKNOWN_PRODUCT' });
  });
});

describe('a human founder playing the core loop', () => {
  it('develops, launches, markets and earns revenue recorded in the ledger', () => {
    const s = soloSeason();
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Acme Cloud', contributionCents: 900_000 });
    const productId = (applyCommand(s, 'h1', { type: 'CREATE_PRODUCT', name: 'Acme Notes', segments: ['freelancers'], priceCents: 1900 }) as { id: string }).id;
    while (s.products[0]!.quality < 150) stepDay(s);
    expect(s.day).toBeGreaterThan(30);
    expect(applyCommand(s, 'h1', { type: 'LAUNCH_PRODUCT', productId }).ok).toBe(true);
    expect(applyCommand(s, 'h1', { type: 'SET_MARKETING_BUDGET', productId, dailyBudgetCents: 3_000 }).ok).toBe(true);
    for (let i = 0; i < 120; i++) stepDay(s);
    const company = s.companies[0]!;
    const is = incomeStatement(s.ledger, company.id, 0, s.day * 24);
    expect(s.products[0]!.customers.freelancers).toBeGreaterThan(0);
    expect(is.revenueCents).toBeGreaterThan(0);
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.MARKETING.code)).toBeGreaterThan(0);
    expect(trialBalance(s.ledger, company.id).isBalanced).toBe(true);
    expect(cashOf(s, company.id)).toBeGreaterThanOrEqual(0);
  });

  it('hires from the shared candidate pool and pays payroll monthly', () => {
    const s = soloSeason();
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Acme Cloud', contributionCents: 900_000 });
    const dev = s.candidates.filter((c) => c.role === 'developer').sort((a, b) => a.askingSalaryCents - b.askingSalaryCents)[0]!;
    expect(applyCommand(s, 'h1', { type: 'HIRE_CANDIDATE', candidateId: dev.id }).ok).toBe(true);
    for (let i = 0; i < 3; i++) stepDay(s); // the candidate answers after three days
    expect(s.companies[0]!.employees).toHaveLength(1);
    expect(s.candidates.some((c) => c.id === dev.id)).toBe(false);
    for (let i = 0; i < 27; i++) stepDay(s);
    const id = s.companies[0]!.id;
    expect(balanceOf(s.ledger, id, ACCOUNTS.SALARIES.code)).toBe(dev.askingSalaryCents);
    expect(balanceOf(s.ledger, id, ACCOUNTS.EMPLOYER_PAYROLL_COSTS.code)).toBe(Math.round(dev.askingSalaryCents * 0.3));
    // €10,000 of capital rarely covers a developer: the debt stays on the books and is flagged.
    const owed = balanceOf(s.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code);
    if (owed > 0) expect(s.companies[0]!.payrollOverdueSinceDay).toBe(30);
    else expect(s.companies[0]!.payrollOverdueSinceDay).toBeNull();
    expect(cashOf(s, id)).toBeGreaterThanOrEqual(0);
  });

  it('a company that cannot pay its staff goes bankrupt after 60 days', () => {
    const s = soloSeason();
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Overreach', contributionCents: 1_000_000 });
    const devs = s.candidates.filter((c) => c.role === 'developer').sort((a, b) => b.askingSalaryCents - a.askingSalaryCents);
    applyCommand(s, 'h1', { type: 'HIRE_CANDIDATE', candidateId: devs[0]!.id });
    for (let i = 0; i < 150 && s.companies[0]!.status === 'active'; i++) stepDay(s);
    expect(s.companies[0]!.status).toBe('bankrupt');
    expect(cashOf(s, s.companies[0]!.id)).toBeGreaterThanOrEqual(0);
  });
});

describe('full AI season', () => {
  it('AI companies respect financial constraints: cash never negative, books always balanced', () => {
    const s = createSeason({ seasonId: 'ai', seed: 'constraints', humans: [] });
    const log: AiDecisionLog[] = [];
    while (s.status === 'running') {
      runAiAgents(s, log);
      stepDay(s);
      for (const c of s.companies) expect(cashOf(s, c.id)).toBeGreaterThanOrEqual(0);
    }
    for (const c of s.companies) expect(trialBalance(s.ledger, c.id).isBalanced).toBe(true);
    expect(s.companies).toHaveLength(8);
    expect(log.filter((l) => l.command.type === 'LAUNCH_PRODUCT' && l.result.ok).length).toBeGreaterThanOrEqual(8);
    expect(log.some((l) => l.command.type === 'MAKE_HIRE_OFFER' && l.result.ok)).toBe(true);
    // Market share is computed by the simulation and sums to 100% across active companies.
    const shares = computeRankings(s).overall.reduce((n, r) => n + r.marketShareBp, 0);
    expect(Math.abs(shares - 10000)).toBeLessThanOrEqual(10);
  });

  it('is deterministic for a seed and differs across seeds', () => {
    const a = createSeason({ seasonId: 'd', seed: 'same', humans: [], lengthDays: 240 });
    const b = createSeason({ seasonId: 'd', seed: 'same', humans: [], lengthDays: 240 });
    const c = createSeason({ seasonId: 'd', seed: 'other', humans: [], lengthDays: 240 });
    runToEnd(a);
    runToEnd(b);
    runToEnd(c);
    expect(serializeSeason(a)).toBe(serializeSeason(b));
    expect(serializeSeason(a)).not.toBe(serializeSeason(c));
  });

  it('SQLite save → recover → continue gives the same result as an uninterrupted season', async () => {
    const straight = createSeason({ seasonId: 'p', seed: 'persist', humans: [], lengthDays: 300 });
    runToEnd(straight);
    const resumed = createSeason({ seasonId: 'p', seed: 'persist', humans: [], lengthDays: 300 });
    while (resumed.day < 150) {
      runAiAgents(resumed);
      stepDay(resumed);
    }
    const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-resume-'));
    const path = join(dir, 'p.sqlite');
    const store = SeasonStore.create(path, resumed, {}, 1);
    await store.close();
    const recovered = recoverSeason(path, 2)!;
    const reloaded = recovered.state;
    await recovered.store.close();
    rmSync(dir, { recursive: true, force: true });
    runToEnd(reloaded);
    // Compared as data: the journal read back from SQLite lists the same fields in another key order.
    expect(JSON.parse(serializeSeason(reloaded))).toEqual(JSON.parse(serializeSeason(straight)));
  });

  it('rankings put bankrupt companies last and expose the five secondary rankings', () => {
    const s = createSeason({ seasonId: 'r', seed: 'rank', humans: [{ id: 'h1', name: 'Idle human' }], lengthDays: 360 });
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Doomed', contributionCents: 1_000_000 });
    const pricey = s.candidates.filter((c) => c.role === 'developer').sort((a, b) => b.askingSalaryCents - a.askingSalaryCents)[0]!;
    applyCommand(s, 'h1', { type: 'HIRE_CANDIDATE', candidateId: pricey.id });
    runToEnd(s);
    const r = computeRankings(s);
    expect(r.overall.at(-1)!.companyName).toBe('Doomed');
    expect(r.overall.at(-1)!.status).toBe('bankrupt');
    expect(Object.keys(r.secondary)).toHaveLength(5);
    expect(r.overall[0]!.rank).toBe(1);
  });
});

describe('equity financing', () => {
  it('refuses founders without a live product and amounts out of range', () => {
    const s = soloSeason();
    applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Early Days', contributionCents: 900_000 });
    expect(applyCommand(s, 'h1', { type: 'REQUEST_FINANCING', archetypeId: 'business_angel', amountCents: 2_500_000 })).toMatchObject({ code: 'NO_LIVE_PRODUCT' });
    expect(applyCommand(s, 'h1', { type: 'REQUEST_FINANCING', archetypeId: 'business_angel', amountCents: 100 })).toMatchObject({ code: 'AMOUNT_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'REQUEST_FINANCING', archetypeId: 'santa', amountCents: 100 })).toMatchObject({ code: 'UNKNOWN_INVESTOR' });
    expect(applyCommand(s, 'h1', { type: 'ACCEPT_OFFER', offerId: 'offer_999' })).toMatchObject({ code: 'UNKNOWN_OFFER' });
  });

  it('an accepted round brings cash as share premium and dilutes the founder; valuation is not cash', () => {
    const s = createSeason({ seasonId: 'f', seed: 'funding', humans: [], lengthDays: 720 });
    const log = runToEnd(s);
    const accepted = log.filter((l) => l.command.type === 'ACCEPT_OFFER' && l.result.ok);
    const requested = log.filter((l) => l.command.type === 'REQUEST_FINANCING');
    expect(requested.length).toBeGreaterThan(0);
    for (const c of s.companies) {
      const premium = balanceOf(s.ledger, c.id, ACCOUNTS.SHARE_PREMIUM.code);
      if (premium > 0) expect(c.founderStakeBp).toBeLessThan(10000);
      else expect(c.founderStakeBp).toBe(10000);
      expect(trialBalance(s.ledger, c.id).isBalanced).toBe(true);
    }
    const funded = s.companies.filter((c) => c.founderStakeBp < 10000).length;
    expect(funded).toBe(new Set(accepted.map((a) => a.participantId)).size);
  });
});

describe('bank loans', () => {
  it('lends against MRR, books debt separately from equity, and amortizes it monthly', () => {
    const s = createSeason({ seasonId: 'l', seed: 'loan', humans: [], lengthDays: 720 });
    while (s.day < 360) {
      runAiAgents(s);
      stepDay(s);
    }
    const company = [...s.companies].sort((a, b) => b.history.at(-1)!.mrrCents - a.history.at(-1)!.mrrCents)[0]!;
    const owner = company.ownerId;
    expect(applyCommand(s, owner, { type: 'REQUEST_LOAN', amountCents: 1_000_000_000 })).toMatchObject({ code: 'LOAN_REFUSED' });
    const cashBefore = cashOf(s, company.id);
    const r = applyCommand(s, owner, { type: 'REQUEST_LOAN', amountCents: 120_000 });
    expect(r.ok).toBe(true);
    expect(cashOf(s, company.id)).toBe(cashBefore + 120_000);
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.LOANS_PAYABLE.code)).toBe(120_000);
    while (s.day < 360 + 31) stepDay(s);
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.LOANS_PAYABLE.code)).toBe(120_000 - 5_000);
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.INTEREST_EXPENSE.code)).toBe(800);
    expect(trialBalance(s.ledger, company.id).isBalanced).toBe(true);
  });
});

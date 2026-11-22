import { describe, expect, it } from 'vitest';
import { ACCOUNTS } from '../../shared/constants/accounts.ts';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { balanceOf, trialBalance } from '../../server/src/simulation/finance/ledger.ts';
import { applyCommand, cashOf, companyById, createSeason, motivationTarget, outsourcedDaily, salaryBand, stepDay } from '../../server/src/simulation/season/engine.ts';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { recoverSeason, SeasonStore } from '../../server/src/persistence/season-store.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';

function founded(): { s: SeasonState; companyId: string; productId: string } {
  const s = createSeason({ seasonId: 'o', seed: 'outsourcing', humans: [{ id: 'h1', name: 'Dana' }], capacity: 1, lengthDays: 360 });
  const c = applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Acme Cloud', contributionCents: 800_000 });
  const p = applyCommand(s, 'h1', { type: 'CREATE_PRODUCT', name: 'Acme Pad', segments: ['freelancers'], priceCents: 1900 });
  if (!c.ok || !p.ok) throw new Error('setup failed');
  return { s, companyId: c.id!, productId: p.id! };
}

describe('outsourced development', () => {
  it('prices points at marginal tiers: €30 up to €3,000/month, €45 above', () => {
    expect(outsourcedDaily(0)).toEqual({ cents: 0, milli: 0 });
    expect(outsourcedDaily(300_000)).toEqual({ cents: 10_000, milli: 3_333 });
    const high = outsourcedDaily(600_000);
    expect(high.cents).toBe(20_000);
    expect(high.milli).toBe(3_333 + Math.floor((10_000 * 1000) / 4500));
  });

  it('validates the budget range and ownership', () => {
    const { s } = founded();
    expect(applyCommand(s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: -1 })).toMatchObject({ code: 'BUDGET_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 2_000_001 })).toMatchObject({ code: 'BUDGET_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 1.5 })).toMatchObject({ code: 'INVALID' });
    expect(applyCommand(s, 'intruder', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 100 }).ok).toBe(false);
  });

  it('posts a daily cash expense and speeds up development', () => {
    const a = founded();
    const b = founded();
    expect(applyCommand(b.s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 300_000 }).ok).toBe(true);
    for (let i = 0; i < 10; i++) { stepDay(a.s); stepDay(b.s); }
    const pa = a.s.products.find((p) => p.id === a.productId)!;
    const pb = b.s.products.find((p) => p.id === b.productId)!;
    expect(pb.devMilli).toBeGreaterThan(pa.devMilli + 30_000);
    expect(balanceOf(b.s.ledger, b.companyId, ACCOUNTS.OUTSOURCED_DEVELOPMENT.code)).toBe(100_000);
    expect(cashOf(a.s, a.companyId) - cashOf(b.s, b.companyId)).toBe(100_000);
    expect(trialBalance(b.s.ledger, b.companyId).isBalanced).toBe(true);
  });

  it('skips payment and forfeits points on days the company cannot pay', () => {
    const { s, companyId } = founded();
    applyCommand(s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 2_000_000 });
    for (let i = 0; i < 120; i++) stepDay(s);
    expect(cashOf(s, companyId)).toBeGreaterThanOrEqual(0);
    expect(balanceOf(s.ledger, companyId, ACCOUNTS.OUTSOURCED_DEVELOPMENT.code) % Math.floor(2_000_000 / 30)).toBe(0);
  });

  it('survives a SQLite save/load round trip', async () => {
    const { s, companyId } = founded();
    applyCommand(s, 'h1', { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 150_000 });
    const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-roundtrip-'));
    const path = join(dir, 'o.sqlite');
    const store = SeasonStore.create(path, s, {}, 1);
    store.snapshot(s, 2);
    await store.close();
    const recovered = recoverSeason(path, 3)!;
    const back = recovered.state;
    await recovered.store.close();
    rmSync(dir, { recursive: true, force: true });
    expect(companyById(back, companyId)!.outsourcedMonthlyCents).toBe(150_000);
  });

  it('AI agents never let outsourcing push cash below zero', () => {
    const s = createSeason({ seasonId: 'ai', seed: 'outsourcing-ai', humans: [], lengthDays: 360 });
    let used = false;
    while (s.status === 'running') {
      runAiAgents(s);
      stepDay(s);
      for (const c of s.companies) {
        expect(cashOf(s, c.id)).toBeGreaterThanOrEqual(0);
        if ((c.outsourcedMonthlyCents ?? 0) > 0) used = true;
      }
    }
    expect(used).toBe(true);
  });
});

describe('salary changes', () => {
  function withEmployee(): { s: SeasonState; employeeId: string } {
    const { s } = founded();
    const candidate = s.candidates[0]!;
    expect(applyCommand(s, 'h1', { type: 'HIRE_CANDIDATE', candidateId: candidate.id }).ok).toBe(true);
    for (let i = 0; i < 3; i++) stepDay(s); // the candidate answers after three days
    return { s, employeeId: companyById(s, s.companies[0]!.id)!.employees[0]!.id };
  }

  it('rejects out-of-band salaries and foreign employees', () => {
    const { s, employeeId } = withEmployee();
    const e = s.companies[0]!.employees[0]!;
    const band = salaryBand(e.role);
    expect(applyCommand(s, 'h1', { type: 'SET_EMPLOYEE_SALARY', employeeId, salaryCents: band.min - 1 })).toMatchObject({ code: 'SALARY_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'SET_EMPLOYEE_SALARY', employeeId, salaryCents: band.max + 1 })).toMatchObject({ code: 'SALARY_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'SET_EMPLOYEE_SALARY', employeeId: 'nobody', salaryCents: band.reference })).toMatchObject({ code: 'UNKNOWN_EMPLOYEE' });
  });

  it('a raise lifts motivation over time, a cut hits it at once, payroll follows the new salary', () => {
    const { s, employeeId } = withEmployee();
    const e = s.companies[0]!.employees[0]!;
    const band = salaryBand(e.role);
    const before = e.motivation;
    expect(applyCommand(s, 'h1', { type: 'SET_EMPLOYEE_SALARY', employeeId, salaryCents: Math.floor(band.reference * 1.3) }).ok).toBe(true);
    expect(motivationTarget(e)).toBeGreaterThan(80);
    for (let i = 0; i < 20; i++) stepDay(s);
    expect(e.motivation).toBeGreaterThan(Math.min(before, 75));
    const m = e.motivation;
    expect(applyCommand(s, 'h1', { type: 'SET_EMPLOYEE_SALARY', employeeId, salaryCents: band.min }).ok).toBe(true);
    expect(e.motivation).toBe(m - 10);
    expect(motivationTarget(e)).toBeLessThan(70);
    expect(e.salaryCents).toBe(band.min);
    expect(trialBalance(s.ledger, s.companies[0]!.id).isBalanced).toBe(true);
  });
});

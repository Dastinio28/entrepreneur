import { describe, expect, it } from 'vitest';
import { ACCOUNTS } from '../../shared/constants/accounts.ts';
import { balanceOf } from '../../server/src/simulation/finance/ledger.ts';
import { applyCommand, cashOf, createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { notificationsOf } from '../../server/src/simulation/season/notifications.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';

/** A founder with a developer they can barely afford: the first month-end payroll cannot be paid in full. */
function strained(cheap = false): SeasonState {
  const s = createSeason({ seasonId: 'arrears', seed: 'arrears-seed', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 720 });
  applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: cheap ? 450_000 : 900_000 });
  const dev = s.candidates.filter((c) => c.role === 'developer').sort((a, b) => (cheap ? a.askingSalaryCents - b.askingSalaryCents : b.askingSalaryCents - a.askingSalaryCents))[0]!;
  expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: dev.id, salaryCents: dev.askingSalaryCents }).ok).toBe(true);
  return s;
}

describe('payroll arrears', () => {
  it('pays what the cash allows at month end and keeps the rest overdue (payments are capped at cash)', () => {
    const s = strained();
    while (s.day < 30) stepDay(s);
    const id = s.companies[0]!.id;
    const owedAfter = balanceOf(s.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code);
    expect(owedAfter).toBeGreaterThan(0);
    expect(s.companies[0]!.payrollOverdueSinceDay).toBe(30);
    // The cash that existed went to the staff instead of staying idle.
    expect(cashOf(s, id)).toBeLessThan(100);
    expect(cashOf(s, id)).toBeGreaterThanOrEqual(0);
    expect(notificationsOf(s, 'h1').some((n) => n.kind === 'payroll_missed' && n.severity === 'critical')).toBe(true);
  });

  it('new money pays the arrears the next day and stops the insolvency clock', () => {
    const s = strained(true);
    while (s.day < 30) stepDay(s);
    const company = s.companies[0]!;
    expect(company.payrollOverdueSinceDay).toBe(30);
    expect(applyCommand(s, 'h1', { type: 'TOP_UP_CAPITAL', amountCents: 540_000 }).ok).toBe(true);
    stepDay(s);
    expect(company.payrollOverdueSinceDay).toBeNull();
    expect(balanceOf(s.ledger, company.id, ACCOUNTS.ACCRUED_PAYROLL.code)).toBe(0);
    expect(company.status).toBe('active');
    expect(notificationsOf(s, 'h1')[0]!.title).toBe('Payroll arrears cleared');
  });

  it('a company that never recovers still goes bankrupt after the grace period', () => {
    const s = strained();
    for (let i = 0; i < 120 && s.companies[0]!.status === 'active'; i++) stepDay(s);
    expect(s.companies[0]!.status).toBe('bankrupt');
  });
});

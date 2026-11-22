import { describe, expect, it } from 'vitest';
import { applyCommand, createSeason, salaryBand, stepDay } from '../../server/src/simulation/season/engine.ts';
import { appealBp, competingOffers } from '../../server/src/simulation/season/hiring.ts';
import { notificationsOf } from '../../server/src/simulation/season/notifications.ts';
import { publicRules } from '../../server/src/simulation/season/public-rules.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import { buildView } from '../../server/src/networking/view.ts';

function duel(): SeasonState {
  const s = createSeason({ seasonId: 'offers', seed: 'offers-seed', humans: [{ id: 'h1', name: 'Ada' }, { id: 'h2', name: 'Ben' }], lengthDays: 720 });
  expect(applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: 1_000_000 }).ok).toBe(true);
  expect(applyCommand(s, 'h2', { type: 'CREATE_COMPANY', name: 'Ben Works', contributionCents: 1_000_000 }).ok).toBe(true);
  return s;
}

const company = (s: SeasonState, participantId: string) => s.companies.find((c) => c.ownerId === participantId)!;
const dev = (s: SeasonState) => s.candidates.filter((c) => c.role === 'developer').sort((a, b) => a.id.localeCompare(b.id))[0]!;
const days = (s: SeasonState, n: number) => {
  for (let i = 0; i < n; i++) stepDay(s);
};

describe('hiring offers', () => {
  it('an offer stays pending for three days, then the candidate joins at the offered salary', () => {
    const s = duel();
    const c = dev(s);
    const r = applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents + 20_000 });
    expect(r.ok).toBe(true);
    expect(r.ok && r.id).toMatch(/^hoffer_/);
    expect(company(s, 'h1').employees).toHaveLength(0);
    days(s, 2);
    expect(company(s, 'h1').employees).toHaveLength(0);
    expect(s.hireOffers[0]!.status).toBe('pending');
    days(s, 1);
    const e = company(s, 'h1').employees[0]!;
    expect(e.name).toBe(c.name);
    expect(e.salaryCents).toBe(c.askingSalaryCents + 20_000);
    expect(s.hireOffers[0]!.status).toBe('accepted');
    expect(s.candidates.some((x) => x.id === c.id)).toBe(false);
    expect(notificationsOf(s, 'h1').some((n) => n.kind === 'hire_accepted')).toBe(true);
  });

  it('the best offer by salary and company appeal wins, the loser is told without seeing the winner salary', () => {
    const s = duel();
    const c = dev(s);
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents }).ok).toBe(true);
    expect(competingOffers(s, c.id, company(s, 'h2').id)).toBe(1);
    expect(applyCommand(s, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents + 30_000 }).ok).toBe(true);
    days(s, 3);
    expect(company(s, 'h2').employees.map((e) => e.name)).toEqual([c.name]);
    expect(company(s, 'h1').employees).toHaveLength(0);
    expect(s.hireOffers.find((o) => o.companyId === company(s, 'h1').id)!.status).toBe('rejected');
    const note = notificationsOf(s, 'h1').find((n) => n.kind === 'hire_rejected')!;
    expect(note.body).toContain('better offer');
    expect(note.body).not.toMatch(/\d{4,}/);
    expect(JSON.stringify(note)).not.toContain(String(c.askingSalaryCents + 30_000));
  });

  it('company appeal breaks an equal-salary race, and an earlier offer wins a perfect tie', () => {
    const tie = duel();
    const c = dev(tie);
    applyCommand(tie, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents });
    applyCommand(tie, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents });
    days(tie, 3);
    expect(company(tie, 'h2').employees).toHaveLength(1); // h2 bid first
    const s = duel();
    company(s, 'h2').payrollOverdueSinceDay = 0; // h2 has a payroll problem: appeal -500 bp
    expect(appealBp(s, company(s, 'h2'))).toBe(-500);
    const d = dev(s);
    applyCommand(s, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: d.id, salaryCents: d.askingSalaryCents });
    applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: d.id, salaryCents: d.askingSalaryCents });
    days(s, 3);
    expect(company(s, 'h1').employees).toHaveLength(1);
    expect(company(s, 'h2').employees).toHaveLength(0);
  });

  it('an offer far below the asking salary is refused by the candidate', () => {
    const s = duel();
    const c = dev(s);
    const low = Math.max(salaryBand('developer').min, Math.floor(c.askingSalaryCents * 0.8));
    if (low >= Math.floor(c.askingSalaryCents * 0.9)) return; // asking salary already near the band floor
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: low }).ok).toBe(true);
    days(s, 3);
    expect(company(s, 'h1').employees).toHaveLength(0);
    expect(notificationsOf(s, 'h1').some((n) => n.kind === 'hire_rejected' && n.body.includes('too low'))).toBe(true);
  });

  it('validates the salary range, duplicates and the pending limit; withdrawing is free', () => {
    const s = duel();
    const c = dev(s);
    const band = salaryBand('developer');
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: band.min - 100 })).toMatchObject({ ok: false, code: 'SALARY_RANGE' });
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: 'cand_nope', salaryCents: band.min })).toMatchObject({ ok: false, code: 'UNKNOWN_CANDIDATE' });
    const first = applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents });
    expect(first.ok).toBe(true);
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents })).toMatchObject({ ok: false, code: 'OFFER_PENDING' });
    const offerId = first.ok ? (first.id as string) : '';
    expect(applyCommand(s, 'h2', { type: 'WITHDRAW_HIRE_OFFER', offerId })).toMatchObject({ ok: false, code: 'UNKNOWN_OFFER' });
    expect(applyCommand(s, 'h1', { type: 'WITHDRAW_HIRE_OFFER', offerId }).ok).toBe(true);
    expect(applyCommand(s, 'h1', { type: 'WITHDRAW_HIRE_OFFER', offerId })).toMatchObject({ ok: false, code: 'OFFER_CLOSED' });
    days(s, 3);
    expect(company(s, 'h1').employees).toHaveLength(0);
    expect(s.hireOffers.find((o) => o.id === offerId)!.status).toBe('withdrawn');
    const limit = publicRules().hiring.maxPendingOffers;
    const others = s.candidates.filter((x) => x.id !== c.id && x.availableUntilDay > s.day + 6).slice(0, limit + 1);
    const results = others.map((x) => applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: x.id, salaryCents: Math.min(salaryBand(x.role).max, Math.max(salaryBand(x.role).min, x.askingSalaryCents)) }));
    expect(results).toHaveLength(limit + 1);
    expect(results.filter((r) => r.ok)).toHaveLength(limit);
    expect(results.at(-1)).toMatchObject({ ok: false, code: 'TOO_MANY_OFFERS' });
  });

  it('the deprecated HIRE_CANDIDATE makes an offer at the asking salary', () => {
    const s = duel();
    const c = dev(s);
    const r = applyCommand(s, 'h1', { type: 'HIRE_CANDIDATE', candidateId: c.id });
    expect(r.ok).toBe(true);
    expect(s.hireOffers[0]).toMatchObject({ candidateId: c.id, salaryCents: c.askingSalaryCents, status: 'pending' });
  });

  it('the same seed and commands resolve the same way (determinism)', () => {
    const run = () => {
      const s = duel();
      const c = dev(s);
      applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents + 10_000 });
      applyCommand(s, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents + 10_000 });
      days(s, 5);
      return JSON.stringify({ offers: s.hireOffers, h1: company(s, 'h1').employees, h2: company(s, 'h2').employees, notes: s.notifications });
    };
    expect(run()).toBe(run());
  });

  it('the view shows rules, competing offers (count only) and the company offers', () => {
    const s = duel();
    const c = dev(s);
    applyCommand(s, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents + 50_000 });
    applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: c.id, salaryCents: c.askingSalaryCents });
    const view = buildView(s, 'h1', () => undefined, []) as any;
    const seen = view.candidates.find((x: any) => x.id === c.id);
    expect(seen.competingOffers).toBe(1);
    expect(JSON.stringify(view)).not.toContain(String(c.askingSalaryCents + 50_000));
    expect(view.company.hireOffers).toHaveLength(1);
    expect(view.company.hireOffers[0]).toMatchObject({ candidateId: c.id, candidateName: c.name, role: 'developer', salaryCents: c.askingSalaryCents, status: 'pending', createdDay: 0, resolvesDay: 3 });
    const band = salaryBand('developer');
    expect(view.rules.salaryRanges.developer).toEqual({ minCents: band.min, maxCents: band.max });
    expect(view.rules).toMatchObject({ maxProductsPerCompany: 3, minPriceCents: 100, maxDailyMarketingCents: 500_000 });
    expect(view.rules.bankruptcy.insolvencyGraceDays).toBe(60);
    expect(view.rules.hiring.offerResolutionDays).toBe(3);
  });
});

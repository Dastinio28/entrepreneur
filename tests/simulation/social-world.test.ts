import { describe, expect, it } from 'vitest';
import { applyCommand, createSeason, stepHour } from '../../server/src/simulation/season/engine.ts';
import { ensureFounders, founderMultiplierBp, founderOf } from '../../server/src/simulation/season/founder-needs.ts';
import { entriesOf } from '../../server/src/simulation/finance/ledger.ts';
import { socialOf } from '../../server/src/simulation/season/social-state.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import type { Command } from '../../server/src/simulation/season/command-types.ts';

function duel(): SeasonState {
  const s = createSeason({ seasonId: 'social', seed: 'social-seed', humans: [{ id: 'h1', name: 'Ada' }, { id: 'h2', name: 'Ben' }], lengthDays: 720 });
  expect(applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: 600_000 }).ok).toBe(true);
  expect(applyCommand(s, 'h2', { type: 'CREATE_COMPANY', name: 'Ben Works', contributionCents: 600_000 }).ok).toBe(true);
  ensureFounders(s);
  return s;
}
const act = (s: SeasonState, id: string, activity: string, placeId: string | null) =>
  expect(applyCommand(s, id, { type: 'FOUNDER_ACTIVITY', activity, placeId } as Command, 'system').ok).toBe(true);
const hours = (s: SeasonState, n: number) => {
  for (let i = 0; i < n; i++) stepHour(s);
};
const score = (s: SeasonState, a: string, b: string) => socialOf(s).relations[[a, b].sort().join('|')] ?? 0;
const wake = (s: SeasonState) => {
  for (const id of ['h1', 'h2']) act(s, id, 'idle', 'plaza');
};

describe('hourly clock and founder needs', () => {
  it('a day is 24 hours and the economic day runs on the last hour', () => {
    const s = duel();
    expect(s.day).toBe(0);
    hours(s, 23);
    expect(s.day).toBe(0);
    hours(s, 1);
    expect(s.day).toBe(1);
    expect(s.hour ?? 0).toBe(0);
  });

  it('sleeping restores energy, working drains it and a tired founder is less productive', () => {
    const s = duel();
    const f = founderOf(s, 'h1')!;
    act(s, 'h1', 'working', 'coworking');
    hours(s, 6);
    const tired = f.energy;
    expect(tired).toBeLessThan(100);
    const lowMultiplier = founderMultiplierBp(f);
    act(s, 'h1', 'sleeping', null);
    hours(s, 6);
    expect(f.energy).toBeGreaterThan(tired);
    expect(founderMultiplierBp(f)).toBeGreaterThanOrEqual(lowMultiplier);
  });

  it('gym raises physical health, the park raises mental health', () => {
    const s = duel();
    const f = founderOf(s, 'h1')!;
    f.physical = 50;
    f.mental = 50;
    act(s, 'h1', 'gym', 'gym');
    hours(s, 2);
    expect(f.physical).toBeGreaterThan(50);
    f.mental = 50;
    act(s, 'h1', 'park', 'park_lawn');
    hours(s, 2);
    expect(f.mental).toBeGreaterThan(50);
  });

  it('exhaustion ends in a burnout that locks the founder out of work', () => {
    const s = duel();
    const f = founderOf(s, 'h1')!;
    f.energy = 5;
    act(s, 'h1', 'working', 'coworking');
    hours(s, 30);
    expect(f.activity === 'burnout' || f.burnoutUntilDay !== null).toBe(true);
    expect(applyCommand(s, 'h1', { type: 'MEET_CLIENTS' }).ok).toBe(false);
  });

  it('FOUNDER_ACTIVITY is system-only', () => {
    const s = duel();
    expect(applyCommand(s, 'h1', { type: 'FOUNDER_ACTIVITY', activity: 'gym', placeId: 'gym' } as Command, 'human')).toMatchObject({ ok: false, code: 'SYSTEM_ONLY' });
  });
});

describe('relations', () => {
  it('compliments raise the score within -100..+100', () => {
    const s = duel();
    for (let i = 0; i < 4; i++) {
      wake(s);
      applyCommand(s, 'h1', { type: 'SOCIAL_INTERACT', targetId: 'h2', kind: 'compliment' });
      hours(s, 6);
    }
    expect(score(s, 'h1', 'h2')).toBeGreaterThan(0);
    expect(score(s, 'h1', 'h2')).toBeLessThanOrEqual(100);
  });

  it('an insult lowers the relation; hostile actions need a rivalry', () => {
    const s = duel();
    wake(s);
    expect(applyCommand(s, 'h1', { type: 'SOCIAL_INTERACT', targetId: 'h2', kind: 'insult' }).ok).toBe(true);
    expect(score(s, 'h1', 'h2')).toBeLessThan(0);
    expect(applyCommand(s, 'h1', { type: 'SMEAR_CAMPAIGN', targetId: 'h2', budgetCents: 100_000 })).toMatchObject({ ok: false, code: 'NOT_RIVALS' });
    expect(applyCommand(s, 'h1', { type: 'DECLARE_RIVALRY', targetId: 'h2' }).ok).toBe(true);
    expect(score(s, 'h1', 'h2')).toBeLessThanOrEqual(-30);
    expect(applyCommand(s, 'h1', { type: 'SOCIAL_INTERACT', targetId: 'nobody', kind: 'talk' }).ok).toBe(false);
  });
});

describe('partnership, loan between founders and hostile actions', () => {
  const friends = (s: SeasonState): void => {
    socialOf(s).relations['h1|h2'] = 60;
  };

  it('a founder loan is recorded in a balanced ledger', () => {
    const s = duel();
    friends(s);
    const entries = entriesOf(s.ledger).length;
    const offer = applyCommand(s, 'h1', { type: 'OFFER_FOUNDER_LOAN', targetId: 'h2', amountCents: 300_000, rateBp: 500, termDays: 90, fromPersonal: false });
    expect(offer.ok).toBe(true);
    expect(applyCommand(s, 'h2', { type: 'RESPOND_FOUNDER_LOAN', loanId: offer.ok ? offer.id! : '', accept: true }).ok).toBe(true);
    expect(entriesOf(s.ledger).length).toBeGreaterThan(entries);
    let debit = 0;
    let credit = 0;
    for (const e of entriesOf(s.ledger)) {
      for (const l of e.lines) {
        debit += l.debitCents;
        credit += l.creditCents;
      }
    }
    expect(debit).toBe(credit);
    expect(socialOf(s).founderLoans[0]).toMatchObject({ status: 'active', outstandingCents: 300_000 });
  });

  it('a loan to a non-friend is refused', () => {
    const s = duel();
    expect(applyCommand(s, 'h1', { type: 'OFFER_FOUNDER_LOAN', targetId: 'h2', amountCents: 300_000, rateBp: 500, termDays: 90, fromPersonal: false })).toMatchObject({ ok: false, code: 'NOT_FRIENDS' });
  });

  it('a co-marketing partnership is proposed, accepted and active', () => {
    const s = duel();
    friends(s);
    const p = applyCommand(s, 'h1', { type: 'PROPOSE_PARTNERSHIP', targetId: 'h2', kind: 'co_marketing', days: 14, budgetCents: 200_000 });
    expect(p.ok).toBe(true);
    expect(applyCommand(s, 'h2', { type: 'RESPOND_PARTNERSHIP', partnershipId: p.ok ? p.id! : '', accept: true }).ok).toBe(true);
    expect(socialOf(s).partnerships.some((x) => x.status === 'active')).toBe(true);
  });

  it('poaching resolves within a day, even against a retention bonus', () => {
    const s = duel();
    const c2 = s.companies.find((c) => c.ownerId === 'h2')!;
    const cand = s.candidates.find((c) => c.role === 'developer')!;
    expect(applyCommand(s, 'h2', { type: 'MAKE_HIRE_OFFER', candidateId: cand.id, salaryCents: cand.askingSalaryCents + 20_000 }).ok).toBe(true);
    hours(s, 24 * 3);
    expect(c2.employees).toHaveLength(1);
    applyCommand(s, 'h1', { type: 'DECLARE_RIVALRY', targetId: 'h2' });
    const emp = c2.employees[0]!;
    expect(applyCommand(s, 'h1', { type: 'POACH_EMPLOYEE', targetId: 'h2', employeeId: emp.id, salaryCents: emp.salaryCents + 100_000 }).ok).toBe(true);
    expect(applyCommand(s, 'h2', { type: 'RETENTION_BONUS', employeeId: emp.id, bonusCents: 100_000 }).ok).toBe(true);
    hours(s, 25);
    expect(socialOf(s).hostile.find((h) => h.kind === 'poach')!.status).not.toBe('pending');
  });

  it('a smear campaign is parried by a PR response; a price war needs a shared segment', () => {
    const s = duel();
    applyCommand(s, 'h1', { type: 'DECLARE_RIVALRY', targetId: 'h2' });
    const smear = applyCommand(s, 'h1', { type: 'SMEAR_CAMPAIGN', targetId: 'h2', budgetCents: 200_000 });
    expect(smear.ok).toBe(true);
    const id = smear.ok ? smear.id! : '';
    expect(applyCommand(s, 'h2', { type: 'PR_RESPONSE', campaignId: id, budgetCents: 100_000 }).ok).toBe(true);
    expect(socialOf(s).hostile.find((h) => h.id === id)!.prBudgetCents).toBe(100_000);
    expect(applyCommand(s, 'h1', { type: 'DECLARE_PRICE_WAR', targetId: 'h2', segmentId: 'freelancers' })).toMatchObject({ ok: false, code: 'NO_PRODUCT_IN_SEGMENT' });
  });
});

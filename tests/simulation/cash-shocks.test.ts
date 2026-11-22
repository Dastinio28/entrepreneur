/** Cash shock events (ECONOMY_RULES 22.4): customers lost at once, an emergency bill, delayed money. */
import { describe, expect, it } from 'vitest';
import { applyOnsetEffects } from '../../server/src/simulation/season/events.ts';
import { applyCommand, cashOf, createSeason, mrrOf, stepDay } from '../../server/src/simulation/season/engine.ts';
import { balanceOf } from '../../server/src/simulation/finance/ledger.ts';
import type { ActiveEvent, SeasonState } from '../../server/src/simulation/season/state.ts';

function liveCompany(): { state: SeasonState; companyId: string } {
  const state = createSeason({ seasonId: 'shock', seed: 'shock-1', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 720 });
  expect(applyCommand(state, 'h1', { type: 'CREATE_COMPANY', name: 'Shock Co', contributionCents: 900_000 }).ok).toBe(true);
  const created = applyCommand(state, 'h1', { type: 'CREATE_PRODUCT', name: 'Shocker', segments: ['freelancers', 'small_business'], priceCents: 1900 });
  expect(created.ok).toBe(true);
  const product = state.products[0]!;
  product.status = 'live';
  product.quality = 600;
  product.customers.freelancers = 1000;
  product.customers.small_business = 100;
  return { state, companyId: state.companies[0]!.id };
}

const event = (partial: Partial<ActiveEvent> & Pick<ActiveEvent, 'effects'>): ActiveEvent => ({ id: 'x', name: 'Test shock', description: 'd', startDay: 0, endDay: 40, segment: null, ...partial });

describe('cash shock events', () => {
  it('customer_loss removes a share of the segment customers at once', () => {
    const { state } = liveCompany();
    applyOnsetEffects(state, event({ segment: 'freelancers', effects: [{ target: 'customer_loss', deltaBp: 1800 }] }));
    const p = state.products[0]!;
    expect(p.customers.freelancers).toBe(820);
    expect(p.customers.small_business).toBe(100); // other segments untouched
    expect(p.lostThisMonth).toBe(180);
  });

  it('incident_cost posts an emergency bill of a share of MRR and pays it from cash', () => {
    const { state, companyId } = liveCompany();
    const mrr = mrrOf(state, state.companies[0]!);
    const cash = cashOf(state, companyId);
    applyOnsetEffects(state, event({ effects: [{ target: 'incident_cost', deltaBp: 1400 }] }));
    const bill = Math.floor((mrr * 1400) / 10000);
    expect(cashOf(state, companyId)).toBe(cash - bill);
    expect(balanceOf(state.ledger, companyId, 2000)).toBe(0); // paid on the spot
  });

  it('incident_cost stays on the books when cash cannot pay it', () => {
    const { state, companyId } = liveCompany();
    state.products[0]!.customers.freelancers = 900_000; // absurd MRR so the bill exceeds the cash
    applyOnsetEffects(state, event({ effects: [{ target: 'incident_cost', deltaBp: 1400 }] }));
    expect(cashOf(state, companyId)).toBe(0);
    expect(balanceOf(state.ledger, companyId, 2000)).toBeGreaterThan(0);
  });

  function closeMonth(state: SeasonState, companyId: string, events: ActiveEvent[]): number {
    state.products[0]!.marketingDailyCents = 0;
    while (state.day < 29) stepDay(state);
    state.events = events;
    const before = cashOf(state, companyId);
    stepDay(state); // day 30: monthly close
    return cashOf(state, companyId) - before;
  }

  it('payout_hold keeps card revenue out of the bank until the hold period passes', () => {
    const normal = liveCompany();
    const held = liveCompany();
    const free = closeMonth(normal.state, normal.companyId, []);
    const withHold = closeMonth(held.state, held.companyId, [event({ endDay: 90, effects: [{ target: 'payout_hold', deltaBp: 2000 }] })]);
    expect(free).toBeGreaterThan(1000_00);
    expect(withHold).toBeLessThan(free);
    // revenue is booked, the money waits in receivables and arrives 20 days later (at the next close)
    expect(balanceOf(held.state.ledger, held.companyId, 1100)).toBeGreaterThan(0);
    const company = held.state.companies[0]!;
    expect(company.pendingInvoices.some((i) => i.dueDay === 50 && i.badDebtBp === 0)).toBe(true);
  });

  it('collection_delay postpones invoices but not card payments', () => {
    const base = liveCompany();
    const delayed = liveCompany();
    closeMonth(base.state, base.companyId, []);
    closeMonth(delayed.state, delayed.companyId, [event({ endDay: 90, effects: [{ target: 'collection_delay', deltaBp: 4000 }] })]);
    const dueDays = (s: SeasonState) => s.companies[0]!.pendingInvoices.map((i) => i.dueDay);
    expect(dueDays(base.state)).toEqual([60]); // 30 + 30 term
    expect(dueDays(delayed.state)).toEqual([100]); // + 40 days of delay
    expect(balanceOf(delayed.state.ledger, delayed.companyId, 1100)).toBe(balanceOf(base.state.ledger, base.companyId, 1100));
  });
});

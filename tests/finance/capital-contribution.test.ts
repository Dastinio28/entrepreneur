import { describe, expect, it } from 'vitest';
import { ACCOUNTS } from '../../shared/constants/accounts.ts';
import type { Tick } from '../../shared/models/index.ts';
import {
  INCORPORATION_FEE_CENTS,
  SEASON_ENDOWMENT_CENTS,
  capitalContributionDraft,
  incorporationFeeDraft,
  seasonEndowmentDraft,
} from '../../server/src/simulation/finance/entries.ts';
import {
  balanceOf,
  createLedger,
  entriesOf,
  postEntry,
  registerEntity,
  toEntry,
  trialBalance,
  validateEntry,
} from '../../server/src/simulation/finance/ledger.ts';
import type { Ledger } from '../../server/src/simulation/finance/ledger.ts';
import { fromEuros } from '../../server/src/simulation/finance/money.ts';
import { balanceSheet, cashFlow, incomeStatement } from '../../server/src/simulation/finance/statements.ts';

const PERSON = 'person_1';
const COMPANY = 'company_1';
const T0 = 0 as Tick;

function founded(): Ledger {
  let ledger = createLedger('season_1');
  ledger = registerEntity(ledger, PERSON, 'person');
  ledger = registerEntity(ledger, COMPANY, 'company');
  ledger = postEntry(ledger, toEntry(ledger, seasonEndowmentDraft(PERSON, T0)));
  ledger = postEntry(ledger, toEntry(ledger, capitalContributionDraft(PERSON, COMPANY, T0, fromEuros('5000.00'), 'cmd_1')));
  ledger = postEntry(ledger, toEntry(ledger, incorporationFeeDraft(COMPANY, T0, 'cmd_1')));
  return ledger;
}

describe('endowment, contribution and incorporation fee', () => {
  it('uses the brief amounts', () => {
    expect(SEASON_ENDOWMENT_CENTS).toBe(1_000_000);
    expect(INCORPORATION_FEE_CENTS).toBe(25_000);
  });

  it('gives the person €5,000 cash and €5,000 of company shares', () => {
    const ledger = founded();
    expect(balanceOf(ledger, PERSON, ACCOUNTS.CASH.code)).toBe(500_000);
    expect(balanceOf(ledger, PERSON, ACCOUNTS.INVESTMENTS_IN_SHARES.code)).toBe(500_000);
    expect(balanceOf(ledger, PERSON, ACCOUNTS.OWNER_EQUITY.code)).toBe(1_000_000);
  });

  it('gives the company €4,750 cash, €5,000 share capital and a €250 loss', () => {
    const ledger = founded();
    expect(balanceOf(ledger, COMPANY, ACCOUNTS.CASH.code)).toBe(475_000);
    expect(balanceOf(ledger, COMPANY, ACCOUNTS.SHARE_CAPITAL.code)).toBe(500_000);
    expect(balanceOf(ledger, COMPANY, ACCOUNTS.OTHER_OPERATING_EXPENSES.code)).toBe(25_000);
    expect(incomeStatement(ledger, COMPANY, 0, 0).netIncomeCents).toBe(-25_000);

    const bs = balanceSheet(ledger, COMPANY, 0);
    expect(bs.assetsCents).toBe(475_000);
    expect(bs.equityCents).toBe(475_000); // 500,000 share capital - 25,000 net loss
    expect(bs.isBalanced).toBe(true);
  });

  it('records the contribution as four lines over two entities, each balanced', () => {
    const entry = entriesOf(founded())[1];
    expect(entry?.type).toBe('CAPITAL_CONTRIBUTION');
    expect(entry?.lines).toHaveLength(4);
    expect(new Set(entry?.lines.map((l) => l.entityId))).toEqual(new Set([PERSON, COMPANY]));
    for (const entity of [PERSON, COMPANY]) {
      const own = entry?.lines.filter((l) => l.entityId === entity) ?? [];
      expect(own).toHaveLength(2);
      expect(own.reduce((s, l) => s + l.debitCents, 0)).toBe(own.reduce((s, l) => s + l.creditCents, 0));
    }
  });

  it('never lets the person and the company share a line or an account balance', () => {
    const ledger = founded();
    for (const entry of entriesOf(ledger)) {
      for (const line of entry.lines) {
        expect([PERSON, COMPANY]).toContain(line.entityId);
      }
    }
    // Person-only and company-only accounts stay separate.
    expect(balanceOf(ledger, COMPANY, ACCOUNTS.INVESTMENTS_IN_SHARES.code)).toBe(0);
    expect(balanceOf(ledger, PERSON, ACCOUNTS.SHARE_CAPITAL.code)).toBe(0);
    expect(trialBalance(ledger, PERSON).isBalanced).toBe(true);
    expect(trialBalance(ledger, COMPANY).isBalanced).toBe(true);
    // Moving money between them requires the contribution entry: cash totals add up to the endowment minus the fee.
    const cash = balanceOf(ledger, PERSON, ACCOUNTS.CASH.code) + balanceOf(ledger, COMPANY, ACCOUNTS.CASH.code);
    expect(cash).toBe(SEASON_ENDOWMENT_CENTS - INCORPORATION_FEE_CENTS);
  });

  it('classifies cash flows: contribution is financing, the fee is operating', () => {
    const ledger = founded();
    expect(cashFlow(ledger, COMPANY, 0, 0)).toMatchObject({ operatingCents: -25_000, financingCents: 500_000, netCents: 475_000 });
    expect(cashFlow(ledger, PERSON, 0, 0)).toMatchObject({ financingCents: 500_000, netCents: 500_000 });
  });

  it('builds drafts that pass validation and reject bad amounts', () => {
    const ledger = createLedger('s');
    const registered = registerEntity(registerEntity(ledger, PERSON, 'person'), COMPANY, 'company');
    expect(validateEntry(registered, toEntry(registered, capitalContributionDraft(PERSON, COMPANY, T0, 100, null)))).toEqual([]);
    expect(() => capitalContributionDraft(PERSON, COMPANY, T0, 0, null)).toThrow(RangeError);
    expect(() => capitalContributionDraft(PERSON, COMPANY, T0, -5, null)).toThrow(RangeError);
    expect(() => capitalContributionDraft(PERSON, COMPANY, T0, 10.5, null)).toThrow();
    expect(() => incorporationFeeDraft(COMPANY, T0, null, 0)).toThrow(RangeError);
  });
});

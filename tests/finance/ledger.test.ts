import fc from 'fast-check';
import { describe, expect, it } from 'vitest';
import { ACCOUNT_LIST, ACCOUNTS } from '../../shared/constants/accounts.ts';
import type { EntityKind } from '../../shared/constants/accounts.ts';
import type { Cents, JournalEntry, JournalLine, Tick } from '../../shared/models/index.ts';
import {
  LedgerError,
  balanceOf,
  createLedger,
  entriesOf,
  findEntry,
  nextEntryId,
  postEntry,
  registerEntity,
  reverseEntry,
  trialBalance,
  validateEntry,
} from '../../server/src/simulation/finance/ledger.ts';
import type { Ledger, LedgerErrorCode } from '../../server/src/simulation/finance/ledger.ts';
import { balanceSheet } from '../../server/src/simulation/finance/statements.ts';

const PERSON = 'person_1';
const COMPANY = 'company_1';
const OTHER = 'company_2';

function baseLedger(): Ledger {
  let ledger = createLedger('season_1');
  ledger = registerEntity(ledger, PERSON, 'person');
  ledger = registerEntity(ledger, COMPANY, 'company');
  ledger = registerEntity(ledger, OTHER, 'company');
  return ledger;
}

function line(entityId: string, accountCode: number, debit: number, credit: number): JournalLine {
  return { entityId, accountCode, debitCents: debit as Cents, creditCents: credit as Cents };
}

function entryOf(
  ledger: Ledger,
  lines: readonly JournalLine[],
  overrides: Partial<JournalEntry> = {},
): JournalEntry {
  return {
    id: nextEntryId(ledger),
    seasonId: ledger.seasonId,
    tick: 0 as Tick,
    type: 'SEASON_ENDOWMENT',
    memo: 'test',
    causeId: null,
    lines,
    ...overrides,
  };
}

function codes(ledger: Ledger, entry: JournalEntry): LedgerErrorCode[] {
  return validateEntry(ledger, entry).map((issue) => issue.code);
}

const CASH = ACCOUNTS.CASH.code;
const OWNER_EQUITY = ACCOUNTS.OWNER_EQUITY.code;
const SHARE_CAPITAL = ACCOUNTS.SHARE_CAPITAL.code;
const REVENUE = ACCOUNTS.SUBSCRIPTION_REVENUE.code;

describe('validateEntry', () => {
  const ledger = baseLedger();

  it('accepts a balanced two-line entry', () => {
    expect(codes(ledger, entryOf(ledger, [line(PERSON, CASH, 100, 0), line(PERSON, OWNER_EQUITY, 0, 100)]))).toEqual([]);
  });

  it('EMPTY', () => {
    expect(codes(ledger, entryOf(ledger, []))).toEqual(['EMPTY']);
  });

  it('SINGLE_LINE', () => {
    expect(codes(ledger, entryOf(ledger, [line(PERSON, CASH, 100, 0)]))).toContain('SINGLE_LINE');
  });

  it('BOTH_SIDES', () => {
    const result = codes(ledger, entryOf(ledger, [line(PERSON, CASH, 100, 100), line(PERSON, OWNER_EQUITY, 0, 100)]));
    expect(result).toContain('BOTH_SIDES');
  });

  it('ZERO_LINE', () => {
    const result = codes(ledger, entryOf(ledger, [line(PERSON, CASH, 0, 0), line(PERSON, OWNER_EQUITY, 0, 100)]));
    expect(result).toContain('ZERO_LINE');
  });

  it('NOT_INTEGER for floats, NaN and unsafe integers', () => {
    for (const bad of [10.5, Number.NaN, 2 ** 53]) {
      const result = codes(ledger, entryOf(ledger, [line(PERSON, CASH, bad, 0), line(PERSON, OWNER_EQUITY, 0, 100)]));
      expect(result).toContain('NOT_INTEGER');
    }
  });

  it('NEGATIVE_AMOUNT', () => {
    const result = codes(ledger, entryOf(ledger, [line(PERSON, CASH, -100, 0), line(PERSON, OWNER_EQUITY, 0, -100)]));
    expect(result).toContain('NEGATIVE_AMOUNT');
  });

  it('UNBALANCED_ENTITY even when the entry balances overall', () => {
    // Overall debits equal credits (100 each) but person_1 and company_1 are each off by 100.
    const entry = entryOf(ledger, [line(PERSON, CASH, 100, 0), line(COMPANY, SHARE_CAPITAL, 0, 100)]);
    const issues = validateEntry(ledger, entry);
    expect(issues.map((i) => i.code)).toEqual(['UNBALANCED_ENTITY', 'UNBALANCED_ENTITY']);
    expect(issues.map((i) => i.entityId).sort()).toEqual([COMPANY, PERSON]);
  });

  it('UNKNOWN_ACCOUNT', () => {
    const result = codes(ledger, entryOf(ledger, [line(PERSON, 1234, 100, 0), line(PERSON, OWNER_EQUITY, 0, 100)]));
    expect(result).toContain('UNKNOWN_ACCOUNT');
  });

  it('ACCOUNT_NOT_ALLOWED for the entity kind', () => {
    // 1800 Investments in shares is person-only; 3000 Share capital is company-only.
    const personOnCompanyAccount = entryOf(ledger, [line(PERSON, CASH, 100, 0), line(PERSON, SHARE_CAPITAL, 0, 100)]);
    expect(codes(ledger, personOnCompanyAccount)).toEqual(['ACCOUNT_NOT_ALLOWED']);
    const companyOnPersonAccount = entryOf(ledger, [
      line(COMPANY, ACCOUNTS.INVESTMENTS_IN_SHARES.code, 100, 0),
      line(COMPANY, CASH, 0, 100),
    ]);
    expect(codes(ledger, companyOnPersonAccount)).toEqual(['ACCOUNT_NOT_ALLOWED']);
  });

  it('UNKNOWN_ENTITY', () => {
    const result = codes(ledger, entryOf(ledger, [line('ghost_9', CASH, 100, 0), line('ghost_9', OWNER_EQUITY, 0, 100)]));
    expect(result).toContain('UNKNOWN_ENTITY');
  });

  it('SEASON_MISMATCH and BAD_ENTRY_ID', () => {
    const lines = [line(PERSON, CASH, 100, 0), line(PERSON, OWNER_EQUITY, 0, 100)];
    expect(codes(ledger, entryOf(ledger, lines, { seasonId: 'season_2' }))).toEqual(['SEASON_MISMATCH']);
    expect(codes(ledger, entryOf(ledger, lines, { id: 'je_7' }))).toEqual(['BAD_ENTRY_ID']);
  });

  it('INVALID_TICK and TICK_REGRESSION', () => {
    const lines = [line(PERSON, CASH, 100, 0), line(PERSON, OWNER_EQUITY, 0, 100)];
    expect(codes(ledger, entryOf(ledger, lines, { tick: -1 as Tick }))).toEqual(['INVALID_TICK']);
    expect(codes(ledger, entryOf(ledger, lines, { tick: 1.5 as Tick }))).toEqual(['INVALID_TICK']);
    const later = postEntry(ledger, entryOf(ledger, lines, { tick: 10 as Tick }));
    expect(codes(later, entryOf(later, lines, { tick: 9 as Tick }))).toEqual(['TICK_REGRESSION']);
    expect(codes(later, entryOf(later, lines, { tick: 10 as Tick }))).toEqual([]);
  });

  it('reports several issues at once', () => {
    const result = codes(ledger, entryOf(ledger, [line(PERSON, 1234, 0, 0)]));
    expect(result).toEqual(expect.arrayContaining(['SINGLE_LINE', 'ZERO_LINE', 'UNKNOWN_ACCOUNT']));
  });
});

describe('postEntry and balances', () => {
  it('posts without mutating the previous ledger', () => {
    const empty = baseLedger();
    const posted = postEntry(empty, entryOf(empty, [line(PERSON, CASH, 1000, 0), line(PERSON, OWNER_EQUITY, 0, 1000)]));
    expect(posted).not.toBe(empty);
    expect(empty.entryCount).toBe(0);
    expect(entriesOf(empty)).toHaveLength(0);
    expect(balanceOf(empty, PERSON, CASH)).toBe(0);
    expect(posted.entryCount).toBe(1);
    expect(balanceOf(posted, PERSON, CASH)).toBe(1000);
  });

  it('signs balances by normal balance', () => {
    const l0 = baseLedger();
    const l1 = postEntry(l0, entryOf(l0, [line(PERSON, CASH, 1000, 0), line(PERSON, OWNER_EQUITY, 0, 1000)]));
    expect(balanceOf(l1, PERSON, CASH)).toBe(1000); // debit-normal asset
    expect(balanceOf(l1, PERSON, OWNER_EQUITY)).toBe(1000); // credit-normal equity
    const l2 = postEntry(l1, entryOf(l1, [line(PERSON, CASH, 0, 300), line(PERSON, ACCOUNTS.INVESTMENTS_IN_SHARES.code, 300, 0)]));
    expect(balanceOf(l2, PERSON, CASH)).toBe(700);
    expect(balanceOf(l2, PERSON, OWNER_EQUITY)).toBe(1000);
    expect(balanceOf(l2, COMPANY, CASH)).toBe(0);
  });

  it('throws LedgerError with the issue codes for an invalid entry', () => {
    const ledger = baseLedger();
    const bad = entryOf(ledger, [line(PERSON, CASH, 100, 0), line(PERSON, OWNER_EQUITY, 0, 99)]);
    try {
      postEntry(ledger, bad);
      expect.unreachable('postEntry should have thrown');
    } catch (error) {
      expect(error).toBeInstanceOf(LedgerError);
      expect((error as LedgerError).codes).toEqual(['UNBALANCED_ENTITY']);
    }
  });

  it('keeps older versions valid when posting to a stale ledger (branching)', () => {
    const l0 = baseLedger();
    const lines = [line(PERSON, CASH, 100, 0), line(PERSON, OWNER_EQUITY, 0, 100)];
    const l1 = postEntry(l0, entryOf(l0, lines));
    const l2a = postEntry(l1, entryOf(l1, lines, { memo: 'branch a' }));
    const l2b = postEntry(l1, entryOf(l1, lines, { memo: 'branch b' }));
    expect(entriesOf(l2a).map((e) => e.memo)).toEqual(['test', 'branch a']);
    expect(entriesOf(l2b).map((e) => e.memo)).toEqual(['test', 'branch b']);
    expect(entriesOf(l1)).toHaveLength(1);
    expect(balanceOf(l2a, PERSON, CASH)).toBe(200);
    expect(balanceOf(l1, PERSON, CASH)).toBe(100);
  });

  it('registers entities idempotently and refuses a kind change', () => {
    const ledger = baseLedger();
    expect(registerEntity(ledger, PERSON, 'person')).toBe(ledger);
    expect(() => registerEntity(ledger, PERSON, 'company')).toThrow();
  });

  it('finds entries by id', () => {
    const l0 = baseLedger();
    const l1 = postEntry(l0, entryOf(l0, [line(PERSON, CASH, 5, 0), line(PERSON, OWNER_EQUITY, 0, 5)]));
    expect(findEntry(l1, 'je_1')?.memo).toBe('test');
    expect(findEntry(l1, 'je_2')).toBeUndefined();
    expect(findEntry(l1, 'je_0')).toBeUndefined();
    expect(findEntry(l1, 'nope')).toBeUndefined();
  });
});

describe('trialBalance', () => {
  it('lists net balances in the debit or credit column and balances', () => {
    const l0 = baseLedger();
    const l1 = postEntry(l0, entryOf(l0, [line(PERSON, CASH, 1000, 0), line(PERSON, OWNER_EQUITY, 0, 1000)]));
    const tb = trialBalance(l1, PERSON);
    expect(tb.rows).toEqual([
      { accountCode: CASH, accountName: 'Cash', debitCents: 1000, creditCents: 0 },
      { accountCode: OWNER_EQUITY, accountName: 'Owner equity', debitCents: 0, creditCents: 1000 },
    ]);
    expect(tb.totalDebitCents).toBe(1000);
    expect(tb.totalCreditCents).toBe(1000);
    expect(tb.isBalanced).toBe(true);
    expect(trialBalance(l1, COMPANY).rows).toEqual([]);
  });
});

describe('reverseEntry', () => {
  function withEntry() {
    const l0 = baseLedger();
    const original = entryOf(l0, [
      line(COMPANY, CASH, 500, 0),
      line(COMPANY, REVENUE, 0, 500),
    ], { type: 'SUBSCRIPTION_CARD_PAYMENT', tick: 3 as Tick, memo: 'sale' });
    return { l1: postEntry(l0, original), original };
  }

  it('produces a REVERSAL entry with swapped sides that cancels the original', () => {
    const { l1 } = withEntry();
    const reversal = reverseEntry(l1, 'je_1', 4 as Tick);
    expect(reversal.type).toBe('REVERSAL');
    expect(reversal.causeId).toBe('je_1');
    expect(reversal.id).toBe('je_2');
    expect(reversal.memo).toBe('Reversal of je_1: sale');
    expect(reversal.lines).toEqual([line(COMPANY, CASH, 0, 500), line(COMPANY, REVENUE, 500, 0)]);

    const l2 = postEntry(l1, reversal);
    expect(balanceOf(l2, COMPANY, CASH)).toBe(0);
    expect(balanceOf(l2, COMPANY, REVENUE)).toBe(0);
    expect(trialBalance(l2, COMPANY).rows).toEqual([]);
    // The original entry is untouched.
    expect(findEntry(l2, 'je_1')?.type).toBe('SUBSCRIPTION_CARD_PAYMENT');
  });

  it('refuses a missing target, a double reversal and a reversal of a reversal', () => {
    const { l1 } = withEntry();
    expect(() => reverseEntry(l1, 'je_9', 4 as Tick)).toThrow(LedgerError);
    const l2 = postEntry(l1, reverseEntry(l1, 'je_1', 4 as Tick));
    let doubled: LedgerError | undefined;
    try {
      reverseEntry(l2, 'je_1', 5 as Tick);
    } catch (error) {
      doubled = error as LedgerError;
    }
    expect(doubled?.codes).toEqual(['ALREADY_REVERSED']);
    let ofReversal: LedgerError | undefined;
    try {
      reverseEntry(l2, 'je_2', 5 as Tick);
    } catch (error) {
      ofReversal = error as LedgerError;
    }
    expect(ofReversal?.codes).toEqual(['REVERSAL_TARGET_INVALID']);
  });

  it('validates hand-built reversals', () => {
    const { l1 } = withEntry();
    const base = { type: 'REVERSAL' as const, tick: 4 as Tick };
    const missing = entryOf(l1, [line(COMPANY, CASH, 0, 500), line(COMPANY, REVENUE, 500, 0)], { ...base, causeId: null });
    expect(codes(l1, missing)).toEqual(['REVERSAL_TARGET_MISSING']);
    const wrongLines = entryOf(l1, [line(COMPANY, CASH, 0, 400), line(COMPANY, REVENUE, 400, 0)], { ...base, causeId: 'je_1' });
    expect(codes(l1, wrongLines)).toEqual(['REVERSAL_MISMATCH']);
    const sameSide = entryOf(l1, [line(COMPANY, CASH, 500, 0), line(COMPANY, REVENUE, 0, 500)], { ...base, causeId: 'je_1' });
    expect(codes(l1, sameSide)).toEqual(['REVERSAL_MISMATCH']);
    const l2 = postEntry(l1, reverseEntry(l1, 'je_1', 4 as Tick));
    const again = entryOf(l2, [line(COMPANY, CASH, 0, 500), line(COMPANY, REVENUE, 500, 0)], { ...base, causeId: 'je_1' });
    expect(codes(l2, again)).toEqual(['ALREADY_REVERSED']);
  });
});

// ---- property tests -------------------------------------------------------------------------

const ENTITIES: readonly { id: string; kind: EntityKind }[] = [
  { id: 'person_1', kind: 'person' },
  { id: 'person_2', kind: 'person' },
  { id: 'company_1', kind: 'company' },
  { id: 'company_2', kind: 'company' },
];

function allowedAccounts(kind: EntityKind): number[] {
  return ACCOUNT_LIST.filter((a) => a.entityKinds.includes(kind)).map((a) => a.code);
}

const legArbitrary = fc.record({
  entity: fc.integer({ min: 0, max: ENTITIES.length - 1 }),
  debitPick: fc.nat(),
  creditPick: fc.nat(),
  amount: fc.integer({ min: 1, max: 5_000_000_000 }),
});

const entriesArbitrary = fc.array(fc.array(legArbitrary, { minLength: 1, maxLength: 4 }), { minLength: 1, maxLength: 25 });

describe('ledger properties', () => {
  it('keeps every entity trial balance at zero and assets = liabilities + equity + net income', () => {
    fc.assert(
      fc.property(entriesArbitrary, (entries) => {
        let ledger = createLedger('season_p');
        for (const e of ENTITIES) ledger = registerEntity(ledger, e.id, e.kind);

        entries.forEach((legs, index) => {
          const lines: JournalLine[] = [];
          for (const leg of legs) {
            const entity = ENTITIES[leg.entity] as { id: string; kind: EntityKind };
            const accounts = allowedAccounts(entity.kind);
            const debitAccount = accounts[leg.debitPick % accounts.length] as number;
            const creditAccount = accounts[leg.creditPick % accounts.length] as number;
            lines.push(line(entity.id, debitAccount, leg.amount, 0), line(entity.id, creditAccount, 0, leg.amount));
          }
          ledger = postEntry(ledger, entryOf(ledger, lines, { tick: index as Tick }));
        });

        const lastTick = entries.length - 1;
        for (const entity of ENTITIES) {
          const tb = trialBalance(ledger, entity.id);
          expect(tb.isBalanced).toBe(true);
          expect(tb.totalDebitCents).toBe(tb.totalCreditCents);
          const bs = balanceSheet(ledger, entity.id, lastTick);
          expect(bs.isBalanced).toBe(true);
          expect(bs.assetsCents).toBe(bs.liabilitiesCents + bs.equityCents);
        }
      }),
    );
  });

  it('reversing any entry restores the previous balances', () => {
    fc.assert(
      fc.property(entriesArbitrary, fc.nat(), (entries, pick) => {
        let ledger = createLedger('season_r');
        for (const e of ENTITIES) ledger = registerEntity(ledger, e.id, e.kind);
        entries.forEach((legs, index) => {
          const lines: JournalLine[] = [];
          for (const leg of legs) {
            const entity = ENTITIES[leg.entity] as { id: string; kind: EntityKind };
            const accounts = allowedAccounts(entity.kind);
            lines.push(
              line(entity.id, accounts[leg.debitPick % accounts.length] as number, leg.amount, 0),
              line(entity.id, accounts[leg.creditPick % accounts.length] as number, 0, leg.amount),
            );
          }
          ledger = postEntry(ledger, entryOf(ledger, lines, { tick: index as Tick }));
        });
        const target = `je_${(pick % entries.length) + 1}`;
        const before = ledger;
        const after = postEntry(ledger, reverseEntry(ledger, target, entries.length as Tick));
        for (const entity of ENTITIES) {
          expect(trialBalance(after, entity.id).isBalanced).toBe(true);
        }
        // The reversal subtracts exactly the original entry's net effect on every account.
        const original = findEntry(before, target) as JournalEntry;
        const originalNet = new Map<string, number>();
        for (const l of original.lines) {
          const key = `${l.entityId}|${l.accountCode}`;
          originalNet.set(key, (originalNet.get(key) ?? 0) + l.debitCents - l.creditCents);
        }
        for (const [key, net] of originalNet) {
          const [entityId = '', code = ''] = key.split('|');
          const net_of = (ledgerValue: Ledger): number => {
            const balance = ledgerValue.balances.get(entityId)?.get(Number(code));
            return (balance?.debitCents ?? 0) - (balance?.creditCents ?? 0);
          };
          expect(net_of(after)).toBe(net_of(before) - net);
        }
      }),
    );
  });
});

import { DatabaseSync } from 'node:sqlite';
import { describe, expect, it } from 'vitest';
import { ACCOUNT_LIST, findAccount } from '../shared/constants/accounts.ts';
import { CASH_FLOW_CATEGORY, TRANSACTION_TYPES } from '../shared/constants/transaction-types.ts';

describe('toolchain', () => {
  it('runs on Node 24.12 or newer (stable native TypeScript type stripping)', () => {
    const [major = 0, minor = 0] = process.versions.node.split('.').map(Number);
    expect(major > 24 || (major === 24 && minor >= 12)).toBe(true);
  });

  it('provides node:sqlite with exact 64-bit integers', () => {
    const db = new DatabaseSync(':memory:');
    db.exec('CREATE TABLE t (v INTEGER NOT NULL)');
    db.prepare('INSERT INTO t (v) VALUES (?)').run(9_007_199_254_740_991n);
    const select = db.prepare('SELECT v FROM t');
    select.setReadBigInts(true);
    expect((select.get() as { v: bigint }).v).toBe(9_007_199_254_740_991n);
    db.close();
  });
});

describe('shared constants', () => {
  it('has unique account codes and resolves them', () => {
    const codes = ACCOUNT_LIST.map((a) => a.code);
    expect(new Set(codes).size).toBe(codes.length);
    expect(findAccount(1000)?.name).toBe('Cash');
    expect(findAccount(1234)).toBeUndefined();
  });

  it('classifies every non-reversal transaction type for the cash flow statement', () => {
    for (const type of TRANSACTION_TYPES) {
      if (type === 'REVERSAL') continue;
      expect(CASH_FLOW_CATEGORY[type]).toBeDefined();
    }
  });
});

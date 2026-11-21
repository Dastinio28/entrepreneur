/**
 * Immutable double-entry ledger.
 *
 * - A `Ledger` value is never mutated: `postEntry` and `registerEntity` return new ledgers.
 * - Entries are append-only; corrections are REVERSAL entries.
 * - Every entry balances per entity: for each entity, total debits equal total credits.
 * - Entries are posted in non-decreasing tick order and get sequential ids `je_1`, `je_2`, ...
 *
 * Internally the entry log is a shared backing array that each ledger version views through its
 * own `entryCount`. Appending to the newest version pushes in place (amortized O(1)); appending
 * to an older version copies its prefix, so older versions always stay valid and unchanged.
 */
import { ACCOUNT_LIST, findAccount } from '../../../../shared/constants/accounts.ts';
import type { AccountDefinition, EntityKind } from '../../../../shared/constants/accounts.ts';
import type {
  EntityId,
  JournalEntry,
  JournalEntryDraft,
  JournalEntryId,
  SeasonId,
} from '../../../../shared/models/index.ts';
import { cents } from './money.ts';

export const LEDGER_ERROR_CODES = [
  'EMPTY',
  'SINGLE_LINE',
  'NOT_INTEGER',
  'NEGATIVE_AMOUNT',
  'BOTH_SIDES',
  'ZERO_LINE',
  'UNKNOWN_ENTITY',
  'UNKNOWN_ACCOUNT',
  'ACCOUNT_NOT_ALLOWED',
  'UNBALANCED_ENTITY',
  'SEASON_MISMATCH',
  'BAD_ENTRY_ID',
  'INVALID_TICK',
  'TICK_REGRESSION',
  'REVERSAL_TARGET_MISSING',
  'REVERSAL_TARGET_INVALID',
  'ALREADY_REVERSED',
  'REVERSAL_MISMATCH',
] as const;
export type LedgerErrorCode = (typeof LEDGER_ERROR_CODES)[number];

export interface LedgerIssue {
  readonly code: LedgerErrorCode;
  readonly message: string;
  /** Index of the offending line, when the issue concerns a single line. */
  readonly lineIndex?: number;
  /** Offending entity, when the issue concerns one entity. */
  readonly entityId?: EntityId;
}

export class LedgerError extends Error {
  readonly issues: readonly LedgerIssue[];

  constructor(issues: readonly LedgerIssue[]) {
    super(issues.map((issue) => `${issue.code}: ${issue.message}`).join('; '));
    this.name = 'LedgerError';
    this.issues = issues;
  }

  get codes(): readonly LedgerErrorCode[] {
    return this.issues.map((issue) => issue.code);
  }
}

export interface AccountBalance {
  readonly debitCents: number;
  readonly creditCents: number;
}

export interface Ledger {
  readonly seasonId: SeasonId;
  readonly entities: ReadonlyMap<EntityId, EntityKind>;
  readonly entryCount: number;
  /** Tick of the last posted entry, or 0 for an empty ledger. */
  readonly lastTick: number;
  /** Cumulative debit and credit totals per entity and account code. */
  readonly balances: ReadonlyMap<EntityId, ReadonlyMap<number, AccountBalance>>;
  /** Ids of entries that already have a reversal. */
  readonly reversedIds: ReadonlySet<JournalEntryId>;
  /** Shared backing log; only the first `entryCount` items belong to this version. */
  readonly log: JournalEntry[];
}

export function createLedger(seasonId: SeasonId): Ledger {
  return {
    seasonId,
    entities: new Map(),
    entryCount: 0,
    lastTick: 0,
    balances: new Map(),
    reversedIds: new Set(),
    log: [],
  };
}

/** Registers an entity (person or company). Registering the same id and kind again is a no-op. */
export function registerEntity(ledger: Ledger, entityId: EntityId, kind: EntityKind): Ledger {
  const existing = ledger.entities.get(entityId);
  if (existing === kind) return ledger;
  if (existing !== undefined) {
    throw new Error(`Entity ${entityId} is already registered as ${existing}`);
  }
  const entities = new Map(ledger.entities);
  entities.set(entityId, kind);
  return { ...ledger, entities };
}

/** All entries of this ledger version, in posting order. */
export function entriesOf(ledger: Ledger): readonly JournalEntry[] {
  return ledger.log.length === ledger.entryCount ? ledger.log : ledger.log.slice(0, ledger.entryCount);
}

export function nextEntryId(ledger: Ledger): JournalEntryId {
  return `je_${ledger.entryCount + 1}`;
}

/** Finds an entry by id (`je_<n>`), or undefined. */
export function findEntry(ledger: Ledger, id: JournalEntryId): JournalEntry | undefined {
  const match = /^je_([1-9]\d*)$/.exec(id);
  if (match === null) return undefined;
  const index = Number(match[1]) - 1;
  if (index >= ledger.entryCount) return undefined;
  return ledger.log[index];
}

/** Gives a draft its id and season, ready to validate and post. */
export function toEntry(ledger: Ledger, draft: JournalEntryDraft): JournalEntry {
  return { ...draft, id: nextEntryId(ledger), seasonId: ledger.seasonId };
}

function isCentsValue(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value);
}

function lineKey(entityId: string, accountCode: number, debit: number, credit: number): string {
  return `${entityId}|${accountCode}|${debit}|${credit}`;
}

/**
 * Validates an entry against the ledger. Returns every issue found; an empty list means the
 * entry can be posted.
 */
export function validateEntry(ledger: Ledger, entry: JournalEntry): readonly LedgerIssue[] {
  const issues: LedgerIssue[] = [];
  const push = (issue: LedgerIssue): void => {
    issues.push(issue);
  };

  if (entry.seasonId !== ledger.seasonId) {
    push({ code: 'SEASON_MISMATCH', message: `Entry season ${entry.seasonId} differs from ledger season ${ledger.seasonId}` });
  }
  if (entry.id !== nextEntryId(ledger)) {
    push({ code: 'BAD_ENTRY_ID', message: `Expected entry id ${nextEntryId(ledger)}, got ${entry.id}` });
  }
  if (!Number.isSafeInteger(entry.tick) || entry.tick < 0) {
    push({ code: 'INVALID_TICK', message: `Tick must be a non-negative integer, got ${String(entry.tick)}` });
  } else if (entry.tick < ledger.lastTick) {
    push({ code: 'TICK_REGRESSION', message: `Tick ${entry.tick} is before the last posted tick ${ledger.lastTick}` });
  }

  const lines = entry.lines;
  if (lines.length === 0) {
    push({ code: 'EMPTY', message: 'An entry needs at least two lines; this one has none' });
  } else if (lines.length === 1) {
    push({ code: 'SINGLE_LINE', message: 'An entry needs at least two lines; this one has one' });
  }

  let amountsValid = true;
  lines.forEach((line, lineIndex) => {
    const debitOk = isCentsValue(line.debitCents);
    const creditOk = isCentsValue(line.creditCents);
    if (!debitOk || !creditOk) {
      amountsValid = false;
      push({ code: 'NOT_INTEGER', message: 'Line amounts must be safe integer cents', lineIndex, entityId: line.entityId });
    } else if (line.debitCents < 0 || line.creditCents < 0) {
      amountsValid = false;
      push({ code: 'NEGATIVE_AMOUNT', message: 'Line amounts must not be negative', lineIndex, entityId: line.entityId });
    } else if (line.debitCents > 0 && line.creditCents > 0) {
      amountsValid = false;
      push({ code: 'BOTH_SIDES', message: 'A line must be either a debit or a credit, not both', lineIndex, entityId: line.entityId });
    } else if (line.debitCents === 0 && line.creditCents === 0) {
      amountsValid = false;
      push({ code: 'ZERO_LINE', message: 'A line must carry a non-zero amount', lineIndex, entityId: line.entityId });
    }

    const kind = ledger.entities.get(line.entityId);
    if (kind === undefined) {
      push({ code: 'UNKNOWN_ENTITY', message: `Entity ${line.entityId} is not registered`, lineIndex, entityId: line.entityId });
    }
    const account = findAccount(line.accountCode);
    if (account === undefined) {
      push({ code: 'UNKNOWN_ACCOUNT', message: `Unknown account ${line.accountCode}`, lineIndex, entityId: line.entityId });
    } else if (kind !== undefined && !account.entityKinds.includes(kind)) {
      push({
        code: 'ACCOUNT_NOT_ALLOWED',
        message: `Account ${account.code} (${account.name}) is not allowed for a ${kind} entity`,
        lineIndex,
        entityId: line.entityId,
      });
    }
  });

  if (amountsValid && lines.length > 0) {
    const totals = new Map<EntityId, bigint>();
    for (const line of lines) {
      totals.set(line.entityId, (totals.get(line.entityId) ?? 0n) + BigInt(line.debitCents) - BigInt(line.creditCents));
    }
    for (const [entityId, net] of totals) {
      if (net !== 0n) {
        push({
          code: 'UNBALANCED_ENTITY',
          message: `Entity ${entityId} is unbalanced by ${net.toString()} cents (debits minus credits)`,
          entityId,
        });
      }
    }
  }

  if (entry.type === 'REVERSAL') {
    const target = entry.causeId === null ? undefined : findEntry(ledger, entry.causeId);
    if (target === undefined) {
      push({ code: 'REVERSAL_TARGET_MISSING', message: 'A reversal must name the reversed entry in causeId' });
    } else if (target.type === 'REVERSAL') {
      push({ code: 'REVERSAL_TARGET_INVALID', message: 'A reversal cannot be reversed' });
    } else if (ledger.reversedIds.has(target.id)) {
      push({ code: 'ALREADY_REVERSED', message: `Entry ${target.id} is already reversed` });
    } else if (amountsValid) {
      const expected = target.lines.map((l) => lineKey(l.entityId, l.accountCode, l.creditCents, l.debitCents)).sort();
      const actual = lines.map((l) => lineKey(l.entityId, l.accountCode, l.debitCents, l.creditCents)).sort();
      if (expected.length !== actual.length || expected.some((key, i) => key !== actual[i])) {
        push({ code: 'REVERSAL_MISMATCH', message: `Reversal lines do not mirror entry ${target.id}` });
      }
    }
  }

  return issues;
}

function addToBalance(current: AccountBalance | undefined, debit: number, credit: number): AccountBalance {
  return {
    debitCents: cents((current?.debitCents ?? 0) + debit),
    creditCents: cents((current?.creditCents ?? 0) + credit),
  };
}

/** Validates then posts an entry, returning a new ledger. Throws `LedgerError` when invalid. */
export function postEntry(ledger: Ledger, entry: JournalEntry): Ledger {
  const issues = validateEntry(ledger, entry);
  if (issues.length > 0) throw new LedgerError(issues);

  const balances = new Map(ledger.balances);
  const touched = new Map<EntityId, Map<number, AccountBalance>>();
  for (const line of entry.lines) {
    let inner = touched.get(line.entityId);
    if (inner === undefined) {
      inner = new Map(balances.get(line.entityId) ?? []);
      touched.set(line.entityId, inner);
      balances.set(line.entityId, inner);
    }
    inner.set(line.accountCode, addToBalance(inner.get(line.accountCode), line.debitCents, line.creditCents));
  }

  const log = ledger.log.length === ledger.entryCount ? ledger.log : ledger.log.slice(0, ledger.entryCount);
  log.push(entry);

  let reversedIds = ledger.reversedIds;
  if (entry.type === 'REVERSAL' && entry.causeId !== null) {
    const next = new Set(reversedIds);
    next.add(entry.causeId);
    reversedIds = next;
  }

  return {
    ...ledger,
    entryCount: ledger.entryCount + 1,
    lastTick: entry.tick,
    balances,
    reversedIds,
    log,
  };
}

/** Builds the REVERSAL entry (next id, swapped sides) for an existing entry. Does not post it. */
export function reverseEntry(
  ledger: Ledger,
  entryId: JournalEntryId,
  tick: JournalEntry['tick'],
  memo?: string,
): JournalEntry {
  const target = findEntry(ledger, entryId);
  if (target === undefined) {
    throw new LedgerError([{ code: 'REVERSAL_TARGET_MISSING', message: `Entry ${entryId} does not exist` }]);
  }
  if (target.type === 'REVERSAL') {
    throw new LedgerError([{ code: 'REVERSAL_TARGET_INVALID', message: 'A reversal cannot be reversed' }]);
  }
  if (ledger.reversedIds.has(target.id)) {
    throw new LedgerError([{ code: 'ALREADY_REVERSED', message: `Entry ${target.id} is already reversed` }]);
  }
  return {
    id: nextEntryId(ledger),
    seasonId: ledger.seasonId,
    tick,
    type: 'REVERSAL',
    memo: memo ?? `Reversal of ${target.id}: ${target.memo}`,
    causeId: target.id,
    lines: target.lines.map((line) => ({
      entityId: line.entityId,
      accountCode: line.accountCode,
      debitCents: line.creditCents,
      creditCents: line.debitCents,
    })),
  };
}

/** Balance of an account, signed by its normal balance (positive = normal side). */
export function balanceOf(ledger: Ledger, entityId: EntityId, accountCode: number): number {
  const account = findAccount(accountCode);
  if (account === undefined) throw new Error(`Unknown account ${accountCode}`);
  const balance = ledger.balances.get(entityId)?.get(accountCode);
  if (balance === undefined) return 0;
  return signedBalance(account, balance.debitCents, balance.creditCents);
}

export function signedBalance(account: AccountDefinition, debit: number, credit: number): number {
  return account.normalBalance === 'debit' ? debit - credit : credit - debit;
}

export interface TrialBalanceRow {
  readonly accountCode: number;
  readonly accountName: string;
  readonly debitCents: number;
  readonly creditCents: number;
}

export interface TrialBalance {
  readonly entityId: EntityId;
  readonly rows: readonly TrialBalanceRow[];
  readonly totalDebitCents: number;
  readonly totalCreditCents: number;
  readonly isBalanced: boolean;
}

/** Net balance per account in the debit or credit column; totals must match for every entity. */
export function trialBalance(ledger: Ledger, entityId: EntityId): TrialBalance {
  const balances = ledger.balances.get(entityId);
  const rows: TrialBalanceRow[] = [];
  let totalDebit = 0n;
  let totalCredit = 0n;
  for (const account of ACCOUNT_LIST) {
    const balance = balances?.get(account.code);
    if (balance === undefined) continue;
    const net = balance.debitCents - balance.creditCents;
    if (net === 0) continue;
    const debitCents = net > 0 ? net : 0;
    const creditCents = net < 0 ? -net : 0;
    totalDebit += BigInt(debitCents);
    totalCredit += BigInt(creditCents);
    rows.push({ accountCode: account.code, accountName: account.name, debitCents, creditCents });
  }
  return {
    entityId,
    rows,
    totalDebitCents: Number(totalDebit),
    totalCreditCents: Number(totalCredit),
    isBalanced: totalDebit === totalCredit,
  };
}

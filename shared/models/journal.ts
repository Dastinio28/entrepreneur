import type { TransactionType } from '../constants/transaction-types.ts';
import type { Cents, EntityId, JournalEntryId, SeasonId, Tick } from './primitives.ts';

export interface JournalLine {
  readonly entityId: EntityId;
  readonly accountCode: number;
  readonly debitCents: Cents;
  readonly creditCents: Cents;
}

/** An entry as built by a producer, before the ledger assigns it an id. */
export interface JournalEntryDraft {
  readonly tick: Tick;
  readonly type: TransactionType;
  readonly memo: string;
  /** Id of the command, event or process that caused the entry; null for system entries. */
  readonly causeId: string | null;
  readonly lines: readonly JournalLine[];
}

export interface JournalEntry extends JournalEntryDraft {
  readonly id: JournalEntryId;
  readonly seasonId: SeasonId;
}

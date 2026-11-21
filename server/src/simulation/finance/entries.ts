/**
 * Pure builders of journal entry drafts. They only describe the bookkeeping of a transaction;
 * validating a command and deciding whether it may happen is gameplay logic (Phase 2).
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import type { Cents, EntityId, JournalEntryDraft, Tick } from '../../../../shared/models/index.ts';
import { cents, fromEuros } from './money.ts';

/** Personal capital every participant receives at season start: €10,000. */
export const SEASON_ENDOWMENT_CENTS: Cents = fromEuros('10000.00');
/** Fee charged to the company on incorporation: €250. */
export const INCORPORATION_FEE_CENTS: Cents = fromEuros('250.00');

function positive(amount: number, label: string): Cents {
  const value = cents(amount);
  if (value <= 0) throw new RangeError(`${label} must be positive`);
  return value;
}

function line(entityId: EntityId, accountCode: number, side: 'debit' | 'credit', amount: Cents) {
  return {
    entityId,
    accountCode,
    debitCents: (side === 'debit' ? amount : 0) as Cents,
    creditCents: (side === 'credit' ? amount : 0) as Cents,
  };
}

/** SEASON_ENDOWMENT: Dr 1000 Cash / Cr 3900 Owner equity on the person entity. */
export function seasonEndowmentDraft(
  personEntityId: EntityId,
  tick: Tick,
  amountCents: number = SEASON_ENDOWMENT_CENTS,
): JournalEntryDraft {
  const amount = positive(amountCents, 'Endowment');
  return {
    tick,
    type: 'SEASON_ENDOWMENT',
    memo: 'Season starting capital',
    causeId: null,
    lines: [
      line(personEntityId, ACCOUNTS.CASH.code, 'debit', amount),
      line(personEntityId, ACCOUNTS.OWNER_EQUITY.code, 'credit', amount),
    ],
  };
}

/**
 * CAPITAL_CONTRIBUTION: four lines over two entities, each balanced on its own.
 * Person: Dr 1800 Investments in shares / Cr 1000 Cash.
 * Company: Dr 1000 Cash / Cr 3000 Share capital.
 */
export function capitalContributionDraft(
  personEntityId: EntityId,
  companyEntityId: EntityId,
  tick: Tick,
  amountCents: number,
  causeId: string | null,
): JournalEntryDraft {
  const amount = positive(amountCents, 'Contribution');
  return {
    tick,
    type: 'CAPITAL_CONTRIBUTION',
    memo: 'Founder capital contribution',
    causeId,
    lines: [
      line(personEntityId, ACCOUNTS.INVESTMENTS_IN_SHARES.code, 'debit', amount),
      line(personEntityId, ACCOUNTS.CASH.code, 'credit', amount),
      line(companyEntityId, ACCOUNTS.CASH.code, 'debit', amount),
      line(companyEntityId, ACCOUNTS.SHARE_CAPITAL.code, 'credit', amount),
    ],
  };
}

/** INCORPORATION_FEE: Dr 6900 Other operating expenses / Cr 1000 Cash on the company. */
export function incorporationFeeDraft(
  companyEntityId: EntityId,
  tick: Tick,
  causeId: string | null,
  feeCents: number = INCORPORATION_FEE_CENTS,
): JournalEntryDraft {
  const amount = positive(feeCents, 'Fee');
  return {
    tick,
    type: 'INCORPORATION_FEE',
    memo: 'Incorporation fee',
    causeId,
    lines: [
      line(companyEntityId, ACCOUNTS.OTHER_OPERATING_EXPENSES.code, 'debit', amount),
      line(companyEntityId, ACCOUNTS.CASH.code, 'credit', amount),
    ],
  };
}

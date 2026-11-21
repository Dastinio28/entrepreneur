/**
 * Branded numeric types and identifier types shared by every model.
 *
 * Brands are compile-time only: at runtime each value is a plain number or string.
 * Constructors with validation live in the server simulation (money.ts, calendar.ts).
 */

declare const brand: unique symbol;
type Brand<T, B extends string> = T & { readonly [brand]: B };

/** Integer cents. Always a safe integer. */
export type Cents = Brand<number, 'Cents'>;
/** Integer basis points (1 bp = 1/10,000). */
export type Bp = Brand<number, 'Bp'>;
/** Integer parts per million (1 ppm = 1/1,000,000). */
export type Ppm = Brand<number, 'Ppm'>;
/** Integer milli-units (x1000) used to accumulate fractional quantities. */
export type Milli = Brand<number, 'Milli'>;
/** Game tick. One tick is one game hour; tick 0 is Year 1, Month 1, Day 1, 00:00. */
export type Tick = Brand<number, 'Tick'>;

export type SeasonId = string;
export type ParticipantId = string;
export type UserId = string;
/** Person or company entity id, e.g. `person_1` or `company_3`. */
export type EntityId = string;
export type CompanyId = string;
export type ProductId = string;
export type EmployeeId = string;
export type CandidateId = string;
export type LoanId = string;
export type OfferId = string;
export type EventId = string;
/** Journal entry id, e.g. `je_1042`. */
export type JournalEntryId = string;
/** Client command id (UUID string). */
export type CommandId = string;

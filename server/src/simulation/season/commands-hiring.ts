/**
 * Hiring commands. `MAKE_HIRE_OFFER` is the one real hiring path: it creates a pending offer that the
 * candidate answers at the daily tick (hiring.ts). `HIRE_CANDIDATE` is kept for old clients and is
 * documented as deprecated: it makes an offer at the candidate's asking salary. `WITHDRAW_HIRE_OFFER`
 * cancels a pending offer for free.
 */
import { fail } from './command-types.ts';
import type { Command, CommandResult } from './command-types.ts';
import { pendingOffersOf } from './hiring.ts';
import { newId } from './helpers.ts';
import { salaryBand } from './people.ts';
import { cashOf } from './queries.ts';
import { MAX_EMPLOYEES, MAX_PENDING_OFFERS, OFFER_RESOLUTION_DAYS } from './rules.ts';
import type { Company, SeasonState } from './state.ts';

type Of<T extends Command['type']> = Extract<Command, { type: T }>;

export function makeHireOffer(state: SeasonState, company: Company, candidateId: string, salaryCents: number): CommandResult {
  const candidate = state.candidates.find((c) => c.id === candidateId);
  if (candidate === undefined) return fail('UNKNOWN_CANDIDATE', 'Candidate no longer available');
  const band = salaryBand(candidate.role);
  if (salaryCents < band.min || salaryCents > band.max) {
    return fail('SALARY_RANGE', `Salary must be between €${Math.round(band.min / 100)} and €${Math.round(band.max / 100)} per month`);
  }
  const pending = pendingOffersOf(state, company.id);
  if (pending.some((o) => o.candidateId === candidateId)) return fail('OFFER_PENDING', 'You already have an offer waiting for this candidate');
  if (pending.length >= MAX_PENDING_OFFERS) return fail('TOO_MANY_OFFERS', `At most ${MAX_PENDING_OFFERS} offers can wait at once`);
  if (company.employees.length + pending.length >= MAX_EMPLOYEES) return fail('TEAM_LIMIT', 'Team limit reached');
  if (candidate.availableUntilDay <= state.day + OFFER_RESOLUTION_DAYS) return fail('CANDIDATE_LEAVING', 'This candidate will have left before they can answer');
  if (cashOf(state, company.id) < salaryCents) return fail('INSUFFICIENT_FUNDS', 'Cannot pay the recruitment fee (one month of salary)');
  const resolvesDay = state.day + OFFER_RESOLUTION_DAYS;
  const id = newId(state, 'hoffer');
  state.hireOffers.push({
    id,
    companyId: company.id,
    candidateId,
    candidateName: candidate.name,
    role: candidate.role,
    salaryCents,
    status: 'pending',
    createdDay: state.day,
    resolvesDay,
    resolvedDay: null,
  });
  return { ok: true, id, message: `Offer sent to ${candidate.name}. They answer in ${OFFER_RESOLUTION_DAYS} days.` };
}

/** Deprecated instant-hire command: an offer at the asking salary (clamped to the allowed range). */
export function hireCandidate(state: SeasonState, company: Company, cmd: Of<'HIRE_CANDIDATE'>): CommandResult {
  const candidate = state.candidates.find((c) => c.id === cmd.candidateId);
  if (candidate === undefined) return fail('UNKNOWN_CANDIDATE', 'Candidate no longer available');
  const band = salaryBand(candidate.role);
  return makeHireOffer(state, company, cmd.candidateId, Math.max(band.min, Math.min(band.max, candidate.askingSalaryCents)));
}

export function withdrawHireOffer(state: SeasonState, company: Company, cmd: Of<'WITHDRAW_HIRE_OFFER'>): CommandResult {
  const offer = state.hireOffers.find((o) => o.id === cmd.offerId && o.companyId === company.id);
  if (offer === undefined) return fail('UNKNOWN_OFFER', 'Not your offer');
  if (offer.status !== 'pending') return fail('OFFER_CLOSED', 'This offer has already been answered');
  offer.status = 'withdrawn';
  offer.resolvedDay = state.day;
  return { ok: true, id: offer.id, message: `Offer to ${offer.candidateName} withdrawn.` };
}

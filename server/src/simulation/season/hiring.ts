/**
 * Hiring with competition (ECONOMY_RULES 16.9). A company makes a salary offer to a candidate; the
 * offer stays pending for `OFFER_RESOLUTION_DAYS`. When it comes due the candidate looks at every
 * offer due that day, from humans and AI alike, and takes the best one by a deterministic utility:
 * the offered salary scaled by the company's appeal. Losers are told, without seeing anyone's salary.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { entry, line } from './helpers.ts';
import { notifyCompany } from './notifications.ts';
import { cashOf } from './queries.ts';
import { MAX_EMPLOYEES, RESERVATION_BP, RESOLVED_OFFER_KEEP_DAYS } from './rules.ts';
import type { Candidate, Company, HireOffer, SeasonState } from './state.ts';

export function offerSeq(offer: HireOffer): number {
  return Number(offer.id.slice(offer.id.lastIndexOf('_') + 1));
}

export function pendingOffersOf(state: SeasonState, companyId: string): HireOffer[] {
  return state.hireOffers.filter((o) => o.companyId === companyId && o.status === 'pending');
}

/** Pending offers on a candidate from companies other than `exceptCompanyId`. */
export function competingOffers(state: SeasonState, candidateId: string, exceptCompanyId: string | null): number {
  return state.hireOffers.filter((o) => o.status === 'pending' && o.candidateId === candidateId && o.companyId !== exceptCompanyId).length;
}

/** Company appeal in bp, clamped to [-1500, +500] (16.6): live product, growing MRR, clean payroll, solvency. */
export function appealBp(state: SeasonState, company: Company): number {
  const live = state.products.some((p) => p.companyId === company.id && p.status === 'live');
  const h = company.history;
  const last = h[h.length - 1];
  const before = h[h.length - 2];
  const growing = last !== undefined && before !== undefined && before.mrrCents > 0 && ((last.mrrCents - before.mrrCents) * 10000) / before.mrrCents >= 1000;
  const missedPayroll = company.payrollOverdueSinceDay !== null || (last !== undefined && !last.payrollPaidOnTime);
  const insolvent = company.payrollOverdueSinceDay !== null && state.day - company.payrollOverdueSinceDay >= 30;
  const raw = (live ? 200 : 0) + (growing ? 300 : 0) - (missedPayroll ? 500 : 0) - (insolvent ? 1000 : 0);
  return Math.max(-1500, Math.min(500, raw));
}

/** What the candidate compares: the salary scaled by the company's appeal. */
export function effectiveOfferCents(state: SeasonState, company: Company, offer: HireOffer): number {
  return Math.floor((offer.salaryCents * (10000 + appealBp(state, company))) / 10000);
}

function close(state: SeasonState, offer: HireOffer, status: HireOffer['status']): void {
  offer.status = status;
  offer.resolvedDay = state.day;
}

function hire(state: SeasonState, company: Company, candidate: Candidate, offer: HireOffer): void {
  const fee = offer.salaryCents; // recruitment fee: one month of the agreed salary
  entry(state, 'RECRUITMENT_FEE', `Recruitment ${candidate.name}`, [line(company.id, ACCOUNTS.RECRUITMENT.code, fee, 0), line(company.id, ACCOUNTS.CASH.code, 0, fee)]);
  company.employees.push({
    id: candidate.id.replace('cand', 'emp'),
    name: candidate.name,
    role: candidate.role,
    skill: candidate.skill,
    experienceYears: candidate.experienceYears,
    salaryCents: offer.salaryCents,
    motivation: 70,
    hiredDay: state.day,
  });
  state.candidates = state.candidates.filter((c) => c.id !== candidate.id);
}

interface Ranked {
  readonly o: HireOffer;
  readonly company: Company;
  readonly effective: number;
}

/**
 * Resolves every pending offer that is due today, candidate by candidate. Runs once per daily tick,
 * before the candidate pool is refreshed. Deterministic: ties go to the earlier offer.
 */
export function resolveHireOffers(state: SeasonState): void {
  const due = state.hireOffers.filter((o) => o.status === 'pending' && o.resolvesDay <= state.day);
  if (due.length === 0) return;
  const byCandidate = new Map<string, HireOffer[]>();
  for (const o of due) byCandidate.set(o.candidateId, [...(byCandidate.get(o.candidateId) ?? []), o]);
  const companyOf = (id: string) => state.companies.find((c) => c.id === id);
  const said = (o: HireOffer, kind: 'hire_rejected' | 'hire_expired', body: string) => {
    const c = companyOf(o.companyId);
    if (c !== undefined) notifyCompany(state, c, { kind, severity: 'warning', title: `${o.candidateName} said no`, body });
  };
  for (const [candidateId, offers] of [...byCandidate].sort((a, b) => offerSeq(a[1][0]!) - offerSeq(b[1][0]!))) {
    const candidate = state.candidates.find((c) => c.id === candidateId);
    if (candidate === undefined) {
      for (const o of offers) {
        close(state, o, 'rejected');
        said(o, 'hire_rejected', `${o.candidateName} accepted another job before your offer was due.`);
      }
      continue;
    }
    const reservation = Math.floor((candidate.askingSalaryCents * RESERVATION_BP) / 10000);
    const ranked: Ranked[] = [];
    for (const o of offers) {
      const company = companyOf(o.companyId);
      if (company === undefined) close(state, o, 'rejected');
      else ranked.push({ o, company, effective: effectiveOfferCents(state, company, o) });
    }
    ranked.sort((a, b) => b.effective - a.effective || offerSeq(a.o) - offerSeq(b.o));
    let winner: HireOffer | undefined;
    for (const x of ranked) {
      if (x.o.salaryCents < reservation) continue;
      if (x.company.status !== 'active' || x.company.employees.length >= MAX_EMPLOYEES || cashOf(state, x.company.id) < x.o.salaryCents) {
        close(state, x.o, 'rejected');
        said(x.o, 'hire_rejected', `The offer to ${x.o.candidateName} lapsed: your company could not complete the hire (team size or cash for the recruitment fee).`);
        continue;
      }
      winner = x.o;
      hire(state, x.company, candidate, x.o);
      close(state, x.o, 'accepted');
      notifyCompany(state, x.company, {
        kind: 'hire_accepted',
        severity: 'info',
        title: `${candidate.name} joined`,
        body: `${candidate.name} accepted your offer and starts today as ${candidate.role.replace('_', ' ')}.`,
      });
      break;
    }
    for (const x of ranked) {
      if (x.o.status !== 'pending') continue;
      close(state, x.o, 'rejected');
      said(x.o, 'hire_rejected', winner !== undefined ? `${x.o.candidateName} accepted a better offer elsewhere.` : `${x.o.candidateName} found your offer too low.`);
    }
  }
}

/** Expires offers whose candidate left the pool and prunes old resolved offers. Daily, after the pool refresh. */
export function sweepHireOffers(state: SeasonState): void {
  for (const o of state.hireOffers) {
    if (o.status === 'pending' && !state.candidates.some((c) => c.id === o.candidateId)) {
      close(state, o, 'expired');
      const c = state.companies.find((x) => x.id === o.companyId);
      if (c !== undefined) notifyCompany(state, c, { kind: 'hire_expired', severity: 'info', title: `${o.candidateName} is gone`, body: `${o.candidateName} left the candidate market before answering.` });
    }
  }
  state.hireOffers = state.hireOffers.filter((o) => o.status === 'pending' || state.day - (o.resolvedDay ?? state.day) <= RESOLVED_OFFER_KEEP_DAYS);
}

/** This company's offers as the view shows them: pending first, then the latest resolved ones. */
export function hireOffersView(state: SeasonState, company: Company): unknown[] {
  return state.hireOffers
    .filter((o) => o.companyId === company.id)
    .sort((a, b) => Number(b.status === 'pending') - Number(a.status === 'pending') || offerSeq(b) - offerSeq(a))
    .slice(0, 25)
    .map((o) => ({ id: o.id, candidateId: o.candidateId, candidateName: o.candidateName, role: o.role, salaryCents: o.salaryCents, status: o.status, createdDay: o.createdDay, resolvesDay: o.resolvesDay }));
}

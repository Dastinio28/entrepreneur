/**
 * Round 4 parts of the participant view (contract §3.4): `founder`, `social`, `world` and
 * `rules.world`. Private to the participant: relations, partnerships, loans and hostile actions are
 * only the ones they take part in; the feed is public social news.
 */
import { NIGHT_END_HOUR, NIGHT_START_HOUR, founderMultiplierBp, founderOf, homeSlotOf, inBurnout, isNightHour } from '../simulation/season/founder-needs.ts';
import { reputationOf, resolveMentions, scoreOf, tierOf } from '../simulation/season/social-state.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { cityLayout, founderNeeds, socialRules } from '../simulation/world/world-data.ts';
import { PROTOCOL_LIMITS } from '../../../shared/schemas/protocol/messages.ts';

export interface WorldViewExtras {
  /** Real ms per game day of this server (0 = manual clock). */
  readonly msPerDay?: number;
  readonly blocked?: readonly string[];
  readonly muted?: readonly string[];
  /** Whether a human seat is held by an account; unclaimed seats are left out of the relations. */
  readonly isClaimed?: (participantId: string) => boolean;
}

export type NameOf = (participantId: string) => string;

/** "Ada (Golden Co)": the founder name with the company, for mentions in feed and notification texts. */
export function mentionName(state: SeasonState, name: NameOf): NameOf {
  return (id) => {
    const p = state.participants.find((x) => x.id === id);
    const company = p?.companyId === null || p === undefined ? undefined : state.companies.find((c) => c.id === p.companyId);
    return company === undefined ? name(id) : `${name(id)} (${company.name})`;
  };
}

export function founderView(state: SeasonState, participantId: string): Record<string, unknown> {
  const hour = state.hour ?? 0;
  const f = founderOf(state, participantId);
  const start = founderNeeds().start;
  if (f === undefined) {
    return { energy: start.energy, physical: start.physical, mental: start.mental, activity: 'sleeping', placeId: null, productivityBp: 10_000, workedHoursToday: 0, sleptHoursToday: 0, burnoutUntilDay: null, isNight: isNightHour(hour), homeSlot: homeSlotOf(state, participantId) };
  }
  return {
    energy: f.energy,
    physical: f.physical,
    mental: f.mental,
    activity: inBurnout(state, f) ? 'burnout' : f.activity,
    placeId: f.placeId,
    productivityBp: founderMultiplierBp(f),
    workedHoursToday: f.workedHoursToday,
    sleptHoursToday: f.sleptHoursToday,
    burnoutUntilDay: inBurnout(state, f) ? f.burnoutUntilDay : null,
    isNight: isNightHour(hour),
    homeSlot: f.homeSlot,
    lastDayWorkHours: Math.round(f.lastDayWorkMilli / 100) / 10,
    meetClientsToday: f.meetClientsDay === state.day,
  };
}

export function socialView(state: SeasonState, me: string, name: NameOf, extras: WorldViewExtras): Record<string, unknown> {
  const social = state.social;
  const mention = mentionName(state, name);
  const companyName = (id: string) => {
    const p = state.participants.find((x) => x.id === id);
    return p?.companyId === null || p === undefined ? null : (state.companies.find((c) => c.id === p.companyId)?.name ?? null);
  };
  const relations = state.participants
    .filter((p) => p.id !== me && (p.kind === 'ai' || (extras.isClaimed?.(p.id) ?? true)))
    .map((p) => {
      const score = scoreOf(state, me, p.id);
      return {
        participantId: p.id,
        name: name(p.id),
        kind: p.kind,
        companyName: companyName(p.id),
        score,
        tier: tierOf(score),
        incomingRequest: social?.friendRequests.some((r) => r.fromId === p.id && r.toId === me && r.expiresDay > state.day) ?? false,
        outgoingRequest: social?.friendRequests.some((r) => r.fromId === me && r.toId === p.id && r.expiresDay > state.day) ?? false,
        peaceProposed: social?.peaceProposals.some((r) => r.fromId === p.id && r.toId === me && r.expiresDay > state.day) ?? false,
        peaceOutgoing: social?.peaceProposals.some((r) => r.fromId === me && r.toId === p.id && r.expiresDay > state.day) ?? false,
      };
    });
  const partnerships = (social?.partnerships ?? [])
    .filter((p) => p.proposerId === me || p.partnerId === me)
    .map((p) => {
      const other = p.proposerId === me ? p.partnerId : p.proposerId;
      return { id: p.id, kind: p.kind, partnerId: other, partnerName: name(other), status: p.status, endsDay: p.endsDay, budgetCents: p.budgetCents, days: p.days, incoming: p.partnerId === me && p.status === 'proposed', expiresDay: p.expiresDay };
    });
  const founderLoans = (social?.founderLoans ?? [])
    .filter((l) => l.lenderId === me || l.borrowerId === me)
    .map((l) => ({
      id: l.id,
      role: l.lenderId === me ? 'lender' : 'borrower',
      lenderId: l.lenderId,
      lenderName: name(l.lenderId),
      borrowerId: l.borrowerId,
      borrowerName: name(l.borrowerId),
      amountCents: l.amountCents,
      rateBp: l.rateBp,
      termDays: l.termDays,
      fromPersonal: l.fromPersonal,
      status: l.status,
      outstandingCents: l.outstandingCents,
      installments: l.installments,
      installmentsPaid: l.installmentsPaid,
      nextDueDay: l.nextDueDay,
      expiresDay: l.expiresDay,
    }));
  const hostile = (social?.hostile ?? [])
    .filter((h) => h.byId === me || h.targetId === me)
    .map((h) => ({
      id: h.id,
      kind: h.kind,
      byId: h.byId,
      byName: name(h.byId),
      targetId: h.targetId,
      targetName: name(h.targetId),
      status: h.status,
      endsDay: h.endsDay,
      counterable: h.targetId === me && ((h.kind === 'poach' && h.status === 'pending') || (h.kind === 'smear' && h.status === 'active')),
      employeeId: h.employeeId,
      budgetCents: h.budgetCents,
      segmentId: h.segmentId,
    }));
  return {
    reputation: reputationOf(state, me),
    relations,
    partnerships,
    founderLoans,
    hostile,
    blocked: [...(extras.blocked ?? [])],
    muted: [...(extras.muted ?? [])],
    feed: (social?.feed ?? []).slice().reverse().map((f) => ({ day: f.day, hour: f.hour, text: resolveMentions(f.text, mention), kind: f.kind })),
  };
}

export function worldView(state: SeasonState, participantId: string): Record<string, unknown> {
  return { homeSlot: homeSlotOf(state, participantId), places: cityLayout().places.map((p) => ({ id: p.id, gatedCommands: p.gatedCommands })) };
}

export function worldRules(msPerDay: number | undefined): Record<string, unknown> {
  const needs = founderNeeds();
  const social = socialRules();
  return {
    ...(msPerDay === undefined ? {} : { msPerDay }),
    nightStartHour: NIGHT_START_HOUR,
    nightEndHour: NIGHT_END_HOUR,
    needs: { perHour: needs.activities, awakeAtNight: needs.awakeAtNight, productivity: needs.productivity, burnout: needs.burnout, meetClients: needs.meetClients },
    tiers: social.tiers,
    chat: { maxChars: PROTOCOL_LIMITS.chatMaxChars, perSecond: PROTOCOL_LIMITS.chatPerSecond, burst: PROTOCOL_LIMITS.chatBurst },
    movement: cityLayout().movement,
  };
}

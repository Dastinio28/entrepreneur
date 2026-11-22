/**
 * What one participant may see: their own books in full, competitors only through public
 * market data (products, prices, rankings), never another company's ledger.
 */
import { ACCOUNTS } from '../../../shared/constants/accounts.ts';
import { SEGMENT_IDS } from '../../../shared/constants/catalog-ids.ts';
import { balanceOf } from '../simulation/finance/ledger.ts';
import { incomeStatement } from '../simulation/finance/statements.ts';
import { segmentData } from '../simulation/season/catalog.ts';
import { investorArchetypes } from '../simulation/season/financing.ts';
import { cashOf, companyById, monthlyBurnOf, productivityBp, seatStatus } from '../simulation/season/engine.ts';
import { competingOffers, hireOffersView } from '../simulation/season/hiring.ts';
import { notificationsOf } from '../simulation/season/notifications.ts';
import { publicRules } from '../simulation/season/public-rules.ts';
import { companyKpis, computeRankings } from '../simulation/season/ranking.ts';
import type { SeasonRankings } from '../simulation/season/ranking.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { resolveMentions } from '../simulation/season/social-state.ts';
import { founderView, mentionName, socialView, worldRules, worldView } from './view-world.ts';
import type { WorldViewExtras } from './view-world.ts';

interface ArchivedRow {
  readonly kind?: string;
  /** Account of the human who played this row (absent for AI and for seasons played with the legacy name login). */
  readonly accountId?: string;
  readonly participantName?: string;
  readonly companyName?: string;
  readonly rank?: number;
  readonly score?: number;
  readonly mrrCents?: number;
  readonly valuationCents?: number;
}

interface ArchivedSeasonLike {
  readonly seasonId?: string;
  readonly name?: string;
  readonly endedDay?: number;
  readonly competitors?: number;
  readonly rankings?: ArchivedRow[];
}

/** Display name of a season id: `season_3` becomes "Season 3". */
export function seasonLabel(seasonId: string): string {
  const m = /^season_(\d+)$/.exec(seasonId);
  return m ? `Season ${m[1]}` : seasonId;
}

/**
 * This player's finished seasons from the archive, newest first. Signed-in players match on their
 * account id; the legacy name login matches on the name they played under.
 */
function seasonHistoryOf(archive: readonly unknown[], myName: string, myAccountId: string | undefined): unknown[] {
  const out: unknown[] = [];
  for (const raw of archive as ArchivedSeasonLike[]) {
    const rows = raw.rankings ?? [];
    const mine = rows.find((r) => r.kind === 'human' && (myAccountId !== undefined && r.accountId !== undefined ? r.accountId === myAccountId : r.participantName?.toLowerCase() === myName.toLowerCase()));
    if (mine === undefined || raw.seasonId === undefined) continue;
    out.push({
      seasonId: raw.seasonId,
      name: raw.name ?? seasonLabel(raw.seasonId),
      endedDay: raw.endedDay ?? 0,
      rank: mine.rank ?? 0,
      competitors: raw.competitors ?? rows.length,
      scorePoints: mine.score ?? 0,
      mrrCents: mine.mrrCents ?? 0,
      valuationCents: mine.valuationCents ?? 0,
      companyName: mine.companyName ?? '',
    });
  }
  return out.reverse();
}

function overallView(rankings: SeasonRankings, meId: string, name: (id: string) => string): unknown[] {
  return rankings.overall.map((r) => ({
    rank: r.rank,
    companyName: r.companyName,
    founder: name(r.participantId),
    kind: r.kind,
    status: r.status,
    score: r.score,
    mrrCents: r.mrrCents,
    valuationCents: r.valuationCents,
    marketShareBp: r.marketShareBp,
    isMe: r.participantId === meId,
  }));
}

export function buildView(
  state: SeasonState,
  participantId: string,
  displayName: (id: string) => string | undefined,
  archive: unknown[],
  extras: WorldViewExtras = {},
): unknown {
  const me = state.participants.find((p) => p.id === participantId)!;
  const company = me.companyId ? companyById(state, me.companyId) : undefined;
  const name = (id: string) => {
    const p = state.participants.find((x) => x.id === id);
    return displayName(id) ?? p?.name ?? id;
  };
  let companyView: unknown = null;
  if (company) {
    const id = company.id;
    const monthStart = Math.floor(state.day / 30) * 30;
    const month = incomeStatement(state.ledger, id, monthStart * 24, state.day * 24 + 23);
    const total = incomeStatement(state.ledger, id, 0, state.day * 24 + 23);
    companyView = {
      id,
      name: company.name,
      status: company.status,
      kpis: companyKpis(state, company),
      monthlyBurnCents: monthlyBurnOf(state, company),
      balance: {
        cashCents: cashOf(state, id),
        receivablesCents: balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_RECEIVABLE.code),
        payablesCents: balanceOf(state.ledger, id, ACCOUNTS.ACCOUNTS_PAYABLE.code),
        accruedPayrollCents: balanceOf(state.ledger, id, ACCOUNTS.ACCRUED_PAYROLL.code),
        shareCapitalCents: balanceOf(state.ledger, id, ACCOUNTS.SHARE_CAPITAL.code),
      },
      monthToDate: month,
      sinceFounding: total,
      payrollOverdueSinceDay: company.payrollOverdueSinceDay,
      founderStakeBp: company.founderStakeBp,
      offers: company.offers,
      loans: company.loans,
      outsourcedMonthlyCents: company.outsourcedMonthlyCents ?? 0,
      investors: investorArchetypes().map((a) => ({ id: a.id, name: a.displayName, amountMinCents: a.amountMinCents, amountMaxCents: a.amountMaxCents })),
      products: state.products
        .filter((p) => p.companyId === id && p.status !== 'retired')
        .map((p) => ({
          id: p.id,
          name: p.name,
          status: p.status,
          priceCents: p.priceCents,
          quality: p.quality,
          segments: p.segments,
          marketingDailyCents: p.marketingDailyCents,
          awarenessBp: p.awarenessBp,
          customers: p.customers,
        })),
      employees: company.employees.map((e) => ({ ...e, productivityBp: productivityBp(e) })),
      hireOffers: hireOffersView(state, company),
      history: company.history,
    };
  }
  const rankings = computeRankings(state);
  const myName = name(me.id);
  const overall = overallView(rankings, me.id, name);
  const secondary: Record<string, unknown[]> = {};
  for (const [key, list] of Object.entries(rankings.secondary)) {
    secondary[key] = list.map((e, i) => ({ rank: i + 1, companyName: e.companyName, value: e.value, display: e.display, unit: e.unit, isMe: e.participantId === me.id }));
  }
  const myRow = rankings.overall.find((r) => r.participantId === me.id);
  return {
    seasonId: state.seasonId,
    day: state.day,
    endDay: state.endDay,
    status: state.status,
    me: { id: me.id, name: myName, personalCashCents: cashOf(state, me.personEntityId) },
    rules: { ...publicRules(), world: worldRules(extras.msPerDay) },
    seats: seatStatus(state, (id) => displayName(id) !== undefined),
    company: companyView,
    market: SEGMENT_IDS.map((s) => ({
      id: s,
      name: segmentData(s).name,
      referencePriceCents: segmentData(s).referencePriceCents,
      potentialCustomers: state.market[s].potentialCustomers,
      qualityExpectation: state.market[s].qualityExpectation,
      salesRequirement: segmentData(s).sales.requirement,
      products: state.products
        .filter((p) => p.status === 'live' && p.segments.includes(s))
        .map((p) => ({ name: p.name, company: companyById(state, p.companyId)!.name, priceCents: p.priceCents, customers: p.customers[s] })),
    })),
    candidates: state.candidates.map((c) => ({
      id: c.id,
      name: c.name,
      role: c.role,
      skill: c.skill,
      experienceYears: c.experienceYears,
      askingSalaryCents: c.askingSalaryCents,
      competingOffers: competingOffers(state, c.id, company?.id ?? null),
    })),
    rankings: { overall, secondary },
    events: state.events.map((e) => ({ name: e.name, description: e.description, segment: e.segment, endDay: e.endDay })),
    news: state.news.slice(-12).reverse(),
    notifications: notificationsOf(state, me.id).map((n) => ({ ...n, title: resolveMentions(n.title, mentionName(state, name)), body: resolveMentions(n.body, mentionName(state, name)) })),
    founder: founderView(state, me.id),
    social: socialView(state, me.id, name, { isClaimed: (id) => displayName(id) !== undefined, ...extras }),
    world: worldView(state, me.id),
    ...(state.status === 'ended'
      ? { seasonResult: { finalRankings: overall, myRank: myRow?.rank ?? null, competitors: rankings.overall.length, endedDay: state.day } }
      : {}),
    seasonHistory: seasonHistoryOf(archive, myName, me.accountId),
    archive,
  };
}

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
import { cashOf, companyById, monthlyBurnOf, productivityBp } from '../simulation/season/engine.ts';
import { companyKpis, computeRankings } from '../simulation/season/ranking.ts';
import type { SeasonState } from '../simulation/season/state.ts';

export function buildView(
  state: SeasonState,
  participantId: string,
  displayName: (id: string) => string | undefined,
  archive: unknown[],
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
      history: company.history,
    };
  }
  const rankings = computeRankings(state);
  return {
    seasonId: state.seasonId,
    day: state.day,
    endDay: state.endDay,
    status: state.status,
    me: { id: me.id, name: name(me.id), personalCashCents: cashOf(state, me.personEntityId) },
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
    candidates: state.candidates.map((c) => ({ id: c.id, name: c.name, role: c.role, skill: c.skill, experienceYears: c.experienceYears, askingSalaryCents: c.askingSalaryCents })),
    rankings: {
      overall: rankings.overall.map((r) => ({
        rank: r.rank,
        companyName: r.companyName,
        founder: name(r.participantId),
        kind: r.kind,
        status: r.status,
        score: r.score,
        mrrCents: r.mrrCents,
        valuationCents: r.valuationCents,
        marketShareBp: r.marketShareBp,
        isMe: r.participantId === me.id,
      })),
      secondary: rankings.secondary,
    },
    events: state.events.map((e) => ({ name: e.name, description: e.description, segment: e.segment, endDay: e.endDay })),
    news: state.news.slice(-12).reverse(),
    archive,
  };
}

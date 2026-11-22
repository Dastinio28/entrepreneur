import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { applyCommand, createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { MAX_NOTIFICATIONS_KEPT } from '../../server/src/simulation/season/rules.ts';
import { notificationsOf, notify } from '../../server/src/simulation/season/notifications.ts';
import { computeRankings } from '../../server/src/simulation/season/ranking.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import { buildView } from '../../server/src/networking/view.ts';

function solo(lengthDays = 720): SeasonState {
  const s = createSeason({ seasonId: 'n', seed: 'notif-seed', humans: [{ id: 'h1', name: 'Ada' }], lengthDays });
  applyCommand(s, 'h1', { type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: 1_000_000 });
  return s;
}

describe('notifications', () => {
  it('a missed payroll, the insolvency warning and the bankruptcy reach the founder, newest first', () => {
    const s = solo();
    const dev = s.candidates.filter((c) => c.role === 'developer').sort((a, b) => b.askingSalaryCents - a.askingSalaryCents)[0]!;
    expect(applyCommand(s, 'h1', { type: 'MAKE_HIRE_OFFER', candidateId: dev.id, salaryCents: dev.askingSalaryCents }).ok).toBe(true);
    for (let i = 0; i < 150 && s.companies[0]!.status === 'active'; i++) stepDay(s);
    const kinds = notificationsOf(s, 'h1').map((n) => n.kind);
    expect(kinds).toContain('payroll_missed');
    expect(kinds).toContain('low_runway');
    expect(kinds).toContain('insolvency_warning');
    expect(kinds[0]).toBe('bankruptcy');
    const n = notificationsOf(s, 'h1')[0]!;
    expect(Object.keys(n).sort()).toEqual(['body', 'day', 'id', 'kind', 'severity', 'title']);
    expect(n.severity).toBe('critical');
  });

  it('only humans are notified and the store is capped per participant', () => {
    const s = solo();
    notify(s, 'ai_1', { kind: 'event', severity: 'info', title: 'x', body: 'y' });
    expect(s.notifications.some((x) => x.participantId === 'ai_1')).toBe(false);
    for (let i = 0; i < MAX_NOTIFICATIONS_KEPT + 20; i++) notify(s, 'h1', { kind: 'event', severity: 'info', title: `t${i}`, body: 'b' });
    expect(s.notifications.filter((x) => x.participantId === 'h1').length).toBeLessThanOrEqual(MAX_NOTIFICATIONS_KEPT);
    expect(notificationsOf(s, 'h1')).toHaveLength(30);
    expect(notificationsOf(s, 'h1')[0]!.title).toBe(`t${MAX_NOTIFICATIONS_KEPT + 19}`);
  });

  it('warns a month and a week before the end and announces the end with the rank', () => {
    const s = solo(60);
    while (s.status === 'running') stepDay(s);
    const list = notificationsOf(s, 'h1');
    expect(list.filter((n) => n.kind === 'season_ending').map((n) => n.severity).sort()).toEqual(['info', 'warning']);
    expect(list[0]!.kind).toBe('season_ended');
    expect(list[0]!.body).toMatch(/You finished \d+ of \d+/);
  });
});

describe('secondary rankings', () => {
  function aiSeason(days: number): SeasonState {
    const s = createSeason({ seasonId: 'r', seed: 'secondary', humans: [], lengthDays: 720 });
    while (s.day < days) {
      runAiAgents(s);
      stepDay(s);
    }
    return s;
  }

  it('growth and profitability read n/a early in the season, never 100% or -100%', () => {
    const s = aiSeason(75);
    const r = computeRankings(s);
    for (const key of ['highest_growth', 'highest_profitability'] as const) {
      expect(r.secondary[key].length).toBeGreaterThan(0);
      for (const e of r.secondary[key]) {
        expect(e.value).toBeNull();
        expect(e.display).toBe('n/a');
      }
    }
    for (const row of r.overall) {
      expect(row.growthBp).toBeNull();
      expect(row.operatingMarginBp).toBeNull();
    }
  });

  it('later in the season entries carry real values, units and sensible bounds; n/a sorts last', () => {
    const s = aiSeason(540);
    const r = computeRankings(s);
    const growth = r.secondary.highest_growth;
    expect(growth.some((e) => e.value !== null)).toBe(true);
    for (const e of growth) {
      if (e.value === null) expect(e.display).toBe('n/a');
      else {
        expect(e.display).toMatch(/^[+-]\d+\.\d%\/yr$/);
        expect(e.value).toBeGreaterThanOrEqual(-10_000);
        expect(e.value).toBeLessThanOrEqual(50_000);
      }
    }
    const firstNull = growth.findIndex((e) => e.value === null);
    if (firstNull >= 0) expect(growth.slice(firstNull).every((e) => e.value === null)).toBe(true);
    for (const e of r.secondary.highest_profitability) if (e.value !== null) expect(e.display).toMatch(/^[+-]\d+\.\d%$/);
    for (const e of r.secondary.largest_market_share) if (e.value !== null) expect(e.display).toMatch(/^\d+\.\d%$/);
    for (const e of r.secondary.best_innovation) if (e.value !== null) expect(e.display).toMatch(/^\d+ pts$/);
    expect(r.secondary.highest_growth[0]!.unit).toBe('%/yr');
  });

  it('the participant view exposes rank, display, unit and isMe', () => {
    const s = aiSeason(100);
    const view = buildView(s, 'ai_1', () => undefined, []) as any;
    const list = view.rankings.secondary.highest_growth;
    expect(list[0]).toEqual({ rank: 1, companyName: expect.any(String), value: null, display: 'n/a', unit: '%/yr', isMe: expect.any(Boolean) });
    expect(list.filter((e: any) => e.isMe)).toHaveLength(1);
  });
});

/**
 * Calibration guard (ECONOMY_RULES 28): a short batch of seasons with the scripted benchmark players
 * must stay inside the documented bands. A rules or data change that breaks them must re-tune the
 * economy (npm run sim -- --seeds 1-200 --policy competent|top|idle|none) and update ECONOMY_RULES 28.
 * The reference run is 200 seeds; this test replays 10 of them so it stays fast.
 */
import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { computeRankings } from '../../server/src/simulation/season/ranking.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import { createBot } from '../../tools/bot-policies.ts';
import type { PolicyName } from '../../tools/bot-policies.ts';
import { gini } from '../../tools/sim-stats.ts';

const SEEDS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10'];

const cache = new Map<string, SeasonState>();
function play(seed: string, policy: PolicyName | null): SeasonState {
  const key = `${seed}:${policy}`;
  const hit = cache.get(key);
  if (hit !== undefined) return hit;
  const s = createSeason({ seasonId: `cal_${seed}`, seed, humans: policy === null ? [] : [{ id: 'h1', name: 'Bot' }], lengthDays: 720 });
  const bot = policy === null ? undefined : createBot(policy, 'h1');
  while (s.status === 'running') {
    bot?.act(s);
    runAiAgents(s);
    stepDay(s);
  }
  cache.set(key, s);
  return s;
}

const mrrAt24 = (s: SeasonState, ownerId: string) => s.companies.find((c) => c.ownerId === ownerId)!.history.find((h) => h.month === 24)?.mrrCents ?? 0;
const median = (xs: number[]) => [...xs].sort((a, b) => a - b)[Math.floor(xs.length / 2)]!;
const rankOf = (s: SeasonState, ownerId: string) => computeRankings(s).overall.find((r) => r.participantId === ownerId)!.rank;
const crunched = (s: SeasonState, ownerId: string) => {
  const c = s.companies.find((x) => x.ownerId === ownerId)!;
  return c.history.some((h) => !h.payrollPaidOnTime) || c.payrollOverdueSinceDay !== null;
};

describe('calibration bands', () => {
  it('a season has 8 competitors and at most 10% of the AI companies go bankrupt', () => {
    let ai = 0;
    let bankrupt = 0;
    for (const seed of SEEDS) {
      const s = play(seed, null);
      expect(s.companies).toHaveLength(8);
      ai += s.companies.length;
      bankrupt += s.companies.filter((c) => c.status === 'bankrupt').length;
    }
    expect(bankrupt / ai).toBeLessThanOrEqual(0.1);
  });

  it('a cash crunch happens in 60 to 100% of the AI seasons, driven by the risky profiles and the cash shock events', () => {
    let seasonsWithCrunch = 0;
    const perProfile = new Map<string, { n: number; crunch: number }>();
    for (const seed of SEEDS) {
      const s = play(seed, null);
      let any = false;
      for (const p of s.participants) {
        const e = perProfile.get(p.aiProfileId!) ?? { n: 0, crunch: 0 };
        e.n++;
        if (crunched(s, p.id)) {
          e.crunch++;
          any = true;
        }
        perProfile.set(p.aiProfileId!, e);
      }
      if (any) seasonsWithCrunch++;
    }
    expect(seasonsWithCrunch / SEEDS.length).toBeGreaterThanOrEqual(0.6);
    // the cautious profile keeps a cushion: it essentially never misses a payroll
    const fm = perProfile.get('financial_manager')!;
    expect(fm.crunch / fm.n).toBeLessThanOrEqual(0.1);
    // the risky ones are the ones that get squeezed
    const risky = perProfile.get('aggressive_competitor')!;
    expect(risky.crunch).toBeGreaterThan(0);
  });

  it('AI profiles really differ, and the best profile is within a factor 3 of the weakest', () => {
    const byProfile = new Map<string, number[]>();
    for (const seed of SEEDS) {
      const s = play(seed, null);
      for (const c of s.companies) {
        const p = s.participants.find((x) => x.id === c.ownerId)!.aiProfileId!;
        byProfile.set(p, [...(byProfile.get(p) ?? []), c.history.find((h) => h.month === 24)?.mrrCents ?? 0]);
      }
    }
    const medians = [...byProfile.values()].map(median);
    expect(byProfile.size).toBe(5);
    expect(Math.max(...medians) / Math.min(...medians)).toBeLessThanOrEqual(3);
    expect(Math.max(...medians) / Math.min(...medians)).toBeGreaterThan(1.3);
  });

  it('the market is neither a monopoly nor perfectly equal (Gini of market share)', () => {
    for (const seed of SEEDS) {
      const s = play(seed, null);
      const g = gini(computeRankings(s).overall.map((r) => r.marketShareBp));
      expect(g).toBeGreaterThan(0.08);
      expect(g).toBeLessThan(0.5);
    }
  });

  it('a competent player reaches EUR 20,000 to 60,000 MRR at month 24, never falls under EUR 5,000 and ranks 3rd to 5th on average', () => {
    const seasons = SEEDS.map((seed) => play(seed, 'competent'));
    const values = seasons.map((s) => mrrAt24(s, 'h1'));
    expect(median(values)).toBeGreaterThanOrEqual(2_000_000);
    expect(median(values)).toBeLessThanOrEqual(6_000_000);
    expect(Math.min(...values)).toBeGreaterThan(500_000);
    const avgRank = seasons.reduce((n, s) => n + rankOf(s, 'h1'), 0) / seasons.length;
    expect(avgRank).toBeGreaterThanOrEqual(3);
    expect(avgRank).toBeLessThanOrEqual(5);
  });

  it('an excellent player (investors, medium business product, sales team) can pass EUR 100,000 MRR and clearly beats the competent one', () => {
    const top = SEEDS.map((seed) => mrrAt24(play(seed, 'top'), 'h1'));
    const competent = SEEDS.map((seed) => mrrAt24(play(seed, 'competent'), 'h1'));
    expect(median(top)).toBeGreaterThanOrEqual(median(competent) * 2);
    expect(Math.max(...top)).toBeGreaterThanOrEqual(10_000_000);
  });

  it('an idle player decays and ends insolvent or bankrupt', () => {
    let down = 0;
    for (const seed of SEEDS) {
      const s = play(seed, 'idle');
      const c = s.companies.find((x) => x.ownerId === 'h1')!;
      const peak = Math.max(0, ...c.history.map((h) => h.mrrCents));
      expect((c.history.find((h) => h.month === 24)?.mrrCents ?? 0) <= peak * 0.25).toBe(true);
      if (c.status === 'bankrupt' || c.payrollOverdueSinceDay !== null) down++;
    }
    expect(down / SEEDS.length).toBeGreaterThanOrEqual(0.9);
  });
});

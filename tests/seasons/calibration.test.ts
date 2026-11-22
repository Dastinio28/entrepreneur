/**
 * Calibration guard (ECONOMY_RULES 28): a short batch of seasons with the scripted benchmark players
 * must stay inside the documented bands. A rules or data change that breaks them must re-tune the
 * economy (npm run sim -- --seeds 1-100 --policy competent) and update ECONOMY_RULES 28.
 */
import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';
import { createBot } from '../../tools/bot-policies.ts';
import type { PolicyName } from '../../tools/bot-policies.ts';

const SEEDS = ['1', '2', '3', '4', '5', '6', '7', '8'];

function play(seed: string, policy: PolicyName | null): SeasonState {
  const s = createSeason({ seasonId: `cal_${seed}`, seed, humans: policy === null ? [] : [{ id: 'h1', name: 'Bot' }], lengthDays: 720 });
  const bot = policy === null ? undefined : createBot(policy, 'h1');
  while (s.status === 'running') {
    bot?.act(s);
    runAiAgents(s);
    stepDay(s);
  }
  return s;
}

const mrrAt24 = (s: SeasonState, ownerId: string) => s.companies.find((c) => c.ownerId === ownerId)!.history.find((h) => h.month === 24)?.mrrCents ?? 0;
const median = (xs: number[]) => [...xs].sort((a, b) => a - b)[Math.floor(xs.length / 2)]!;

describe('calibration bands', () => {
  it('a season has 8 competitors and no AI company goes bankrupt by design', () => {
    for (const seed of SEEDS) {
      const s = play(seed, null);
      expect(s.companies).toHaveLength(8);
      expect(s.companies.filter((c) => c.status === 'bankrupt')).toHaveLength(0);
    }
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

  it('a competent player reaches EUR 20,000 to 60,000 MRR at month 24 and never falls under EUR 5,000', () => {
    const values = SEEDS.map((seed) => mrrAt24(play(seed, 'competent'), 'h1'));
    expect(median(values)).toBeGreaterThanOrEqual(2_000_000);
    expect(median(values)).toBeLessThanOrEqual(6_000_000);
    expect(Math.min(...values)).toBeGreaterThan(500_000);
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

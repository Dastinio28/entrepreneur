/** AI risk appetite and distress behaviour (AI_DESIGN 8): risky profiles run thin, all of them stop spending when payroll is overdue. */
import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { aiProfile } from '../../server/src/simulation/season/catalog.ts';
import { createSeason, productsOf, stepDay } from '../../server/src/simulation/season/engine.ts';
import { gini } from '../../tools/sim-stats.ts';

describe('AI risk appetite', () => {
  it('growth hackers and aggressive competitors accept 1 to 1.5 months of runway, cautious profiles keep 6 or more', () => {
    expect(aiProfile('growth_hacker').minRunwayMonths).toBeLessThanOrEqual(1);
    expect(aiProfile('aggressive_competitor').minRunwayMonths).toBeLessThanOrEqual(1.5);
    expect(aiProfile('financial_manager').minRunwayMonths).toBeGreaterThanOrEqual(6);
    expect(aiProfile('innovator').minRunwayMonths).toBeGreaterThanOrEqual(6);
  });

  it('an AI whose payroll is overdue cuts marketing and outsourcing the same day', () => {
    const s = createSeason({ seasonId: 'risk', seed: 'risk-1', humans: [], lengthDays: 720 });
    while (s.day < 150) {
      runAiAgents(s);
      stepDay(s);
    }
    const company = s.companies.find((c) => productsOf(s, c).some((p) => p.status === 'live' && p.marketingDailyCents > 0))!;
    expect(company).toBeDefined();
    company.outsourcedMonthlyCents = 300_000;
    company.payrollOverdueSinceDay = s.day - 3;
    runAiAgents(s);
    for (const p of productsOf(s, company)) expect(p.marketingDailyCents).toBe(0);
    expect(company.outsourcedMonthlyCents).toBe(0);
  });

  it('gini of equal shares is 0 and of a monopoly approaches 1', () => {
    expect(gini([10, 10, 10, 10])).toBeCloseTo(0, 6);
    expect(gini([0, 0, 0, 100])).toBeCloseTo(0.75, 6);
    expect(gini([])).toBe(0);
  });
});

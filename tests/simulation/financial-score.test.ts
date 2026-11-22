/** Best financial management ranking: n/a until 3 completed months, then a continuous score without ties. */
import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { computeRankings } from '../../server/src/simulation/season/ranking.ts';

describe('financial management ranking', () => {
  it('is n/a before 3 completed months and then separates the companies', () => {
    for (const seed of ['fm-1', 'fm-2', 'fm-3']) {
      const s = createSeason({ seasonId: seed, seed, humans: [], lengthDays: 720 });
      let early = 0;
      while (s.status === 'running') {
        runAiAgents(s);
        stepDay(s);
        if (s.day === 60) {
          const list = computeRankings(s).secondary.best_financial_management;
          early = list.filter((e) => e.value === null).length;
          expect(early).toBeGreaterThan(0); // companies founded around day 7-30 have under 3 closed months at day 60
          expect(list.every((e) => e.value === null || e.display.endsWith(' pts'))).toBe(true);
        }
        if (s.day === 150 || s.day === 450 || s.day === 720) {
          const list = computeRankings(s).secondary.best_financial_management;
          const values = list.map((e) => e.value);
          expect(values.every((v) => v !== null)).toBe(true);
          expect(new Set(values).size).toBe(values.length); // no ties
          const spread = Math.max(...(values as number[])) - Math.min(...(values as number[]));
          expect(spread).toBeGreaterThan(40);
          expect((values as number[]).every((v) => v >= 0 && v <= 1000)).toBe(true);
        }
      }
    }
  });
});

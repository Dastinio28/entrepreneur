/**
 * Golden determinism test: a fixed seed, a full 720-day season with AI competitors and one scripted
 * human, reduced to a hash of the final journal, rankings and state. The hashes below were recorded
 * BEFORE the engine was split into modules; a refactor must keep them identical. If a deliberate rules
 * change alters behaviour, re-record them and say so in the commit message.
 *
 * Re-recorded on 2026-11-22 (build round 2, server track), deliberately: hiring offers with competition
 * (AI hires through MAKE_HIRE_OFFER), notifications and offers in the state, windowed growth and margin
 * in the score, partial payroll payments with daily arrears retry, and the calibration data changes
 * (freelancer prospect flow, AI pricing stances; ECONOMY_RULES 28.3).
 *
 * Re-recorded again on 2026-11-22 (build round 3, economy track), deliberately: unclaimed seats carry a
 * stand-in identity and the season a registration window (ECONOMY_RULES 31), four cash shock events
 * (22.4), riskier AI floors with a payroll cushion and a distress reflex (AI_DESIGN 8), a medium business
 * recalibration, the continuous financial management score and the repaired euro sign in three
 * notification texts (they were stray cp1252 bytes).
 */
import { createHash } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { applyCommand, createSeason, stepDay } from '../../server/src/simulation/season/engine.ts';
import { entriesOf } from '../../server/src/simulation/finance/ledger.ts';
import { computeRankings } from '../../server/src/simulation/season/ranking.ts';
import type { SeasonState } from '../../server/src/simulation/season/state.ts';

const sha = (text: string): string => createHash('sha256').update(text).digest('hex');

function fingerprint(state: SeasonState) {
  const { ledger, ...rest } = state;
  return {
    journal: sha(JSON.stringify(entriesOf(ledger))),
    rankings: sha(JSON.stringify(computeRankings(state))),
    state: sha(JSON.stringify(rest)),
    entries: entriesOf(ledger).length,
    day: state.day,
  };
}

function aiOnlySeason(): SeasonState {
  const state = createSeason({ seasonId: 'golden_ai', seed: 'golden-seed-1', humans: [], lengthDays: 720 });
  while (state.status === 'running') {
    runAiAgents(state);
    stepDay(state);
  }
  return state;
}

/** A human who plays a fixed script: every command type except the investor round trip failures. */
function scriptedHumanSeason(): { state: SeasonState; results: string[] } {
  const state = createSeason({ seasonId: 'golden_h', seed: 'golden-seed-2', humans: [{ id: 'h1', name: 'Ada' }], lengthDays: 720 });
  const results: string[] = [];
  const run = (cmd: unknown) => {
    const r = applyCommand(state, 'h1', cmd);
    results.push(JSON.stringify(r));
    return r;
  };
  run({ type: 'CREATE_COMPANY', name: 'Golden Co', contributionCents: 700_000 });
  const product = run({ type: 'CREATE_PRODUCT', name: 'Gold', segments: ['freelancers', 'small_business'], priceCents: 2_900 });
  const productId = product.ok ? (product.id as string) : '';
  run({ type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: 90_000 });
  run({ type: 'SET_MARKETING_BUDGET', productId, dailyBudgetCents: 2_000 });
  let launched = false;
  for (let day = 1; day <= 720 && state.status === 'running'; day++) {
    runAiAgents(state);
    if (day >= 30 && day % 5 === 0 && !launched && run({ type: 'LAUNCH_PRODUCT', productId }).ok) launched = true;
    if (day === 41) run({ type: 'SET_PRODUCT_PRICE', productId, priceCents: 3_400 });
    if (day === 260) {
      const dev = state.candidates.find((c) => c.role === 'developer');
      if (dev) run({ type: 'HIRE_CANDIDATE', candidateId: dev.id });
    }
    if (day === 250) run({ type: 'REQUEST_FINANCING', archetypeId: 'business_angel', amountCents: 2_500_000 });
    if (day === 252) {
      const offer = state.companies[0]?.offers[0];
      if (offer) run({ type: 'ACCEPT_OFFER', offerId: offer.id });
    }
    if (day === 330) run({ type: 'REQUEST_LOAN', amountCents: 200_000 });
    if (day === 300) {
      const emp = state.companies[0]?.employees[0];
      if (emp) run({ type: 'SET_EMPLOYEE_SALARY', employeeId: emp.id, salaryCents: emp.salaryCents + 20_000 });
    }
    if (day === 400) run({ type: 'TOP_UP_CAPITAL', amountCents: 50_000 });
    if (day === 500) {
      const emp = state.companies[0]?.employees[0];
      if (emp) run({ type: 'FIRE_EMPLOYEE', employeeId: emp.id });
    }
    stepDay(state);
  }
  return { state, results };
}

describe('golden determinism', () => {
  it('AI-only season with a fixed seed reproduces the recorded fingerprint', () => {
    expect(fingerprint(aiOnlySeason())).toMatchSnapshot();
  });

  it('a scripted human season reproduces the recorded fingerprint and command results', () => {
    const { state, results } = scriptedHumanSeason();
    if (process.env.GOLDEN_DEBUG) console.log(results.join(String.fromCharCode(10)));
    expect({ ...fingerprint(state), results: sha(results.join('\n')) }).toMatchSnapshot();
  });

  it('two runs with the same seed are identical', () => {
    expect(fingerprint(aiOnlySeason())).toEqual(fingerprint(aiOnlySeason()));
  });
});

/**
 * Headless season runner: `npm run sim -- [seed] [humans] [days]`.
 * Runs a season with AI competitors only (humans stay idle) and prints the ranking.
 */
import { runAiAgents } from '../server/src/ai/agent.ts';
import { createSeason, stepDay } from '../server/src/simulation/season/engine.ts';
import { computeRankings } from '../server/src/simulation/season/ranking.ts';

const seed = process.argv[2] ?? 'demo';
const humans = Number(process.argv[3] ?? 0);
const days = Number(process.argv[4] ?? 720);
const state = createSeason({
  seasonId: 'sim',
  seed,
  humans: Array.from({ length: humans }, (_, i) => ({ id: `h${i + 1}`, name: `Human ${i + 1}` })),
  lengthDays: days,
});
const started = performance.now();
while (state.status === 'running') {
  runAiAgents(state);
  stepDay(state);
}
const r = computeRankings(state);
const eur = (c: number) => `€${(c / 100).toLocaleString('en-GB', { maximumFractionDigits: 0 })}`;
console.log(`seed=${seed} days=${state.day} entries=${state.ledger.entryCount} events=${state.news.length} in ${Math.round(performance.now() - started)} ms`);
for (const row of r.overall) {
  console.log(
    `${row.rank}. ${row.companyName.padEnd(20)} ${row.status.padEnd(8)} score ${String(row.score).padStart(4)}  MRR ${eur(row.mrrCents).padStart(9)}  cash ${eur(row.cashCents).padStart(10)}  val ${eur(row.valuationCents).padStart(11)}  cust ${String(row.customers).padStart(5)}  share ${(row.marketShareBp / 100).toFixed(1)}%`,
  );
}

/**
 * Headless season runner and calibration harness.
 *
 *   npm run sim -- [seed] [humans] [days]            one season, AI only, prints the ranking (legacy form)
 *   npm run sim -- --seeds 1-20 [--policy competent] [--days 720]
 *   npm run sim -- --seeds 1-20 --tweak "freelancers.monthlyProspectBp*1.5,small_business.baseConversionBp=1800"
 *
 * `--tweak` overrides data values in memory for one run (segment fields, `profile:<id>.<field>`, or
 * `product.<field>`), with `*` to scale or `=` to set, so a calibration can be tried before editing data/.
 *
 * With `--seeds` it runs many seasons of 8 competitors and prints a calibration report: per AI profile
 * and for the scripted player (`--policy idle|competent|top`, one human seat), the median, 5th and 95th
 * percentile MRR at months 6, 12, 18 and 24, bankruptcies and cash crunches, the Gini coefficient of
 * market share and the scripted player's rank distribution. See ECONOMY_RULES 28 (200 seeds is the
 * reference run: `npm run sim -- --seeds 1-200 --policy competent`).
 */
import { runAiAgents } from '../server/src/ai/agent.ts';
import { catalog } from '../server/src/simulation/season/catalog.ts';
import { createSeason, stepDay } from '../server/src/simulation/season/engine.ts';
import { computeRankings } from '../server/src/simulation/season/ranking.ts';
import type { SeasonState } from '../server/src/simulation/season/state.ts';
import { createBot, POLICY_NAMES } from './bot-policies.ts';
import { gini } from './sim-stats.ts';
import type { PolicyName } from './bot-policies.ts';

const eur = (c: number) => `€${(c / 100).toLocaleString('en-GB', { maximumFractionDigits: 0 })}`;

function parseArgs(argv: string[]): Map<string, string> {
  const out = new Map<string, string>();
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]!;
    if (!a.startsWith('--')) continue;
    const next = argv[i + 1];
    if (next === undefined || next.startsWith('--')) out.set(a.slice(2), 'true');
    else {
      out.set(a.slice(2), next);
      i++;
    }
  }
  return out;
}

/** Applies `--tweak` overrides to the loaded catalog (in memory only). */
function applyTweaks(spec: string | undefined): void {
  if (spec === undefined) return;
  const fm = catalog() as unknown as { segments: Record<string, unknown>[]; aiProfiles: Record<string, unknown>[]; product: Record<string, unknown> };
  for (const item of spec.split(',').filter((x) => x !== '')) {
    const m = /^(.+?)\.([A-Za-z]+)([*=])(-?[\d.]+)$/.exec(item.trim());
    if (!m) throw new Error(`Bad tweak "${item}" (use target.field*1.5 or target.field=100)`);
    const [, target, field, op, raw] = m as unknown as [string, string, string, string, string];
    const value = Number(raw);
    let object: Record<string, unknown> | undefined;
    if (target.startsWith('profile:')) object = fm.aiProfiles.find((p) => p.id === target.slice(8));
    else if (target === 'product') object = fm.product;
    else object = fm.segments.find((x) => x.id === target);
    if (object === undefined || typeof object[field] !== 'number') throw new Error(`Unknown tweak target ${target}.${field}`);
    object[field] = op === '*' ? Math.round((object[field] as number) * value) : value;
  }
}

function parseSeeds(spec: string): string[] {
  const range = /^(\d+)-(\d+)$/.exec(spec);
  if (range) return Array.from({ length: Number(range[2]) - Number(range[1]) + 1 }, (_, i) => String(Number(range[1]) + i));
  return spec.split(',').filter((s) => s !== '');
}

interface CompanyOutcome {
  readonly label: string;
  readonly isBot: boolean;
  readonly status: string;
  /** MRR at the end of game months 6, 12, 18 and 24 (0 before the company had history or after bankruptcy). */
  readonly mrr: readonly number[];
  readonly peakMrr: number;
  readonly crunch: boolean;
  readonly rounds: number;
  readonly valuation: number;
  readonly share: number;
  readonly rank: number;
}

const MONTHS = [6, 12, 18, 24];

function playSeason(seed: string, policy: PolicyName | 'none', days: number): { state: SeasonState; outcomes: CompanyOutcome[]; gini: number } {
  const humans = policy === 'none' ? [] : [{ id: 'h1', name: 'Bot' }];
  const state = createSeason({ seasonId: `sim_${seed}`, seed, humans, lengthDays: days });
  const bot = policy === 'none' ? undefined : createBot(policy, 'h1');
  while (state.status === 'running') {
    bot?.act(state);
    runAiAgents(state);
    stepDay(state);
  }
  const ranking = computeRankings(state);
  const outcomes = state.companies.map((c): CompanyOutcome => {
    const owner = state.participants.find((p) => p.id === c.ownerId)!;
    const row = ranking.overall.find((r) => r.companyId === c.id)!;
    const at = (m: number) => c.history.find((h) => h.month === m)?.mrrCents ?? 0;
    const bankruptAfter = c.status === 'bankrupt' ? (m: number) => (c.history.some((h) => h.month === m && h.payrollPaidOnTime) ? at(m) : 0) : at;
    return {
      label: owner.kind === 'human' ? `bot:${policy}` : `ai:${owner.aiProfileId}`,
      isBot: owner.kind === 'human',
      status: c.status,
      mrr: MONTHS.map((m) => bankruptAfter(m)),
      peakMrr: Math.max(0, ...c.history.map((h) => h.mrrCents)),
      crunch: c.history.some((h) => !h.payrollPaidOnTime) || c.payrollOverdueSinceDay !== null,
      rounds: 10000 - c.founderStakeBp > 0 ? 1 : 0,
      valuation: row.valuationCents,
      share: row.marketShareBp,
      rank: row.rank,
    };
  });
  return { state, outcomes, gini: gini(ranking.overall.map((r) => r.marketShareBp)) };
}

function quantile(sorted: number[], q: number): number {
  if (sorted.length === 0) return 0;
  const i = (sorted.length - 1) * q;
  const lo = Math.floor(i);
  const hi = Math.ceil(i);
  return sorted[lo]! + (sorted[hi]! - sorted[lo]!) * (i - lo);
}

function report(label: string, rows: CompanyOutcome[]): string {
  const col = (i: number) => rows.map((r) => r.mrr[i]!).sort((a, b) => a - b);
  const med = (i: number) => eur(quantile(col(i), 0.5)).padStart(9);
  const bankrupt = rows.filter((r) => r.status === 'bankrupt').length;
  const crunch = rows.filter((r) => r.crunch).length;
  const p5 = eur(quantile(col(3), 0.05)).padStart(9);
  const p95 = eur(quantile(col(3), 0.95)).padStart(9);
  const avgRank = (rows.reduce((n, r) => n + r.rank, 0) / rows.length).toFixed(1);
  return `${label.padEnd(26)} n=${String(rows.length).padStart(3)} | med MRR m6 ${med(0)} m12 ${med(1)} m18 ${med(2)} m24 ${med(3)} | m24 p5 ${p5} p95 ${p95} | bankrupt ${String(bankrupt).padStart(2)} (${Math.round((bankrupt * 100) / rows.length)}%) crunch ${Math.round((crunch * 100) / rows.length)}% | avg rank ${avgRank}`;
}

function batch(args: Map<string, string>): void {
  applyTweaks(args.get('tweak'));
  const seeds = parseSeeds(args.get('seeds') ?? '1-10');
  const days = Number(args.get('days') ?? 720);
  const policyArg = args.get('policy') ?? 'none';
  const policy = (POLICY_NAMES as readonly string[]).includes(policyArg) ? (policyArg as PolicyName) : 'none';
  const started = performance.now();
  const all: CompanyOutcome[] = [];
  const perSeason: { seed: string; crunchCount: number; bankrupt: number; competitors: number }[] = [];
  const ginis: number[] = [];
  for (const seed of seeds) {
    const result = playSeason(seed, policy, days);
    const { outcomes } = result;
    all.push(...outcomes);
    ginis.push(result.gini);
    // Crunch statistics count AI companies only: the scripted player is a separate question.
    const ai = outcomes.filter((o) => !o.isBot);
    perSeason.push({ seed, crunchCount: ai.filter((o) => o.crunch).length, bankrupt: ai.filter((o) => o.status === 'bankrupt').length, competitors: outcomes.length });
  }
  console.log(`seasons=${seeds.length} policy=${policy} days=${days} competitors/season=${all.length / seeds.length} in ${Math.round(performance.now() - started)} ms`);
  const labels = [...new Set(all.map((o) => o.label))].sort();
  for (const l of labels) console.log(report(l, all.filter((o) => o.label === l)));
  const ai = all.filter((o) => !o.isBot);
  console.log(report('ALL AI', ai));
  const aiMedians = labels.filter((l) => l.startsWith('ai:')).map((l) => ({ l, m: quantile(all.filter((o) => o.label === l).map((o) => o.mrr[3]!).sort((a, b) => a - b), 0.5) }));
  const best = Math.max(...aiMedians.map((x) => x.m));
  const worst = aiMedians.reduce((a, b) => (a.m < b.m ? a : b));
  console.log(`AI profile spread: best median ${eur(best)}, worst ${worst.l} ${eur(worst.m)} (factor ${(best / Math.max(1, worst.m)).toFixed(1)}; target within 3x)`);
  const seasonsWithCrunch = perSeason.filter((s) => s.crunchCount > 0).length;
  console.log(`AI seasons with at least one AI cash crunch: ${seasonsWithCrunch}/${seeds.length} (${Math.round((seasonsWithCrunch * 100) / seeds.length)}%; target 60-100%); AI bankrupt ${ai.filter((o) => o.status === 'bankrupt').length}/${ai.length} (${((ai.filter((o) => o.status === 'bankrupt').length * 100) / Math.max(1, ai.length)).toFixed(1)}%; target at most 10%)`);
  const sortedGini = [...ginis].sort((a, b) => a - b);
  console.log(`Gini of market share at season end: median ${quantile(sortedGini, 0.5).toFixed(2)}, 5th ${quantile(sortedGini, 0.05).toFixed(2)}, 95th ${quantile(sortedGini, 0.95).toFixed(2)}`);
  const bots = all.filter((o) => o.isBot);
  if (bots.length > 0) {
    const ranks = bots.map((o) => o.rank);
    const counts = Array.from({ length: 8 }, (_, i) => ranks.filter((r) => r === i + 1).length);
    console.log(`bot final rank: average ${(ranks.reduce((a, b) => a + b, 0) / ranks.length).toFixed(2)}; distribution 1..8 = ${counts.join(' ')}`);
  }
  const idle = all.filter((o) => o.isBot && o.label === 'bot:idle');
  if (idle.length > 0) {
    const decayed = idle.filter((o) => o.mrr[3]! < o.peakMrr * 0.25).length;
    const down = idle.filter((o) => o.status === 'bankrupt' || o.crunch).length;
    console.log(`idle: MRR m24 below 25% of peak in ${Math.round((decayed * 100) / idle.length)}% of seeds; insolvent or bankrupt in ${Math.round((down * 100) / idle.length)}%`);
  }
}

function single(argv: string[]): void {
  const seed = argv[0] ?? 'demo';
  const humans = Number(argv[1] ?? 0);
  const days = Number(argv[2] ?? 720);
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
  console.log(`seed=${seed} days=${state.day} entries=${state.ledger.entryCount} events=${state.news.length} in ${Math.round(performance.now() - started)} ms`);
  for (const row of r.overall) {
    const owner = state.participants.find((p) => p.id === row.participantId)!;
    console.log(
      `${row.rank}. ${row.companyName.padEnd(20)} ${(owner.aiProfileId ?? 'human').padEnd(22)} ${row.status.padEnd(8)} score ${String(row.score).padStart(4)}  MRR ${eur(row.mrrCents).padStart(9)}  cash ${eur(row.cashCents).padStart(10)}  val ${eur(row.valuationCents).padStart(11)}  cust ${String(row.customers).padStart(5)}  share ${(row.marketShareBp / 100).toFixed(1)}%`,
    );
  }
}

const args = parseArgs(process.argv.slice(2));
if (args.has('seeds')) batch(args);
else single(process.argv.slice(2));

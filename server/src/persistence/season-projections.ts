/**
 * Projection tables: a queryable, rebuilt-at-every-snapshot copy of the current companies, products,
 * team, segment states and the day's ranking, plus an events log. They are read models only; the
 * snapshot and the journal stay the source of truth.
 */
import { SEGMENT_IDS } from '../../../shared/constants/catalog-ids.ts';
import { computeRankings } from '../simulation/season/ranking.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import type { SqlClient } from './sql-client.ts';

export function rebuildProjections(db: SqlClient, state: SeasonState): void {
  db.exec('DELETE FROM segment_states; DELETE FROM employees; DELETE FROM products; DELETE FROM companies;');
  const owners = new Map(state.participants.map((p) => [p.id, p.personEntityId]));
  for (const c of state.companies) {
    const founder = owners.get(c.ownerId) as string;
    const outside = 10_000 - c.founderStakeBp;
    db.run(
      `INSERT INTO companies (id, name, founder_entity_id, industry_id, status, founded_tick, shares_outstanding, cap_table_json, office)
       VALUES (?, ?, ?, 'saas', ?, ?, 10000, ?, 'home_office')`,
      c.id,
      c.name,
      founder,
      c.status,
      c.foundedDay * 24,
      JSON.stringify({ founderStakeBp: c.founderStakeBp, externalStakeBp: outside }),
    );
    for (const e of c.employees) {
      db.run(
        `INSERT INTO employees (id, company_id, role_id, name, salary_monthly_cents, experience_years, skill, motivation, hired_tick, left_tick)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)`,
        e.id,
        c.id,
        e.role,
        e.name,
        e.salaryCents,
        e.experienceYears,
        e.skill,
        e.motivation,
        e.hiredDay * 24,
      );
    }
  }
  for (const p of state.products) {
    db.run(
      `INSERT INTO products (id, company_id, name, status, quality_points, development_points_milli, price_cents, target_segment_ids_json, launched_tick)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      p.id,
      p.companyId,
      p.name,
      p.status,
      Math.max(0, Math.min(1000, p.quality)),
      p.devMilli,
      p.priceCents,
      JSON.stringify(p.segments),
      p.launchedDay === null ? null : p.launchedDay * 24,
    );
    for (const s of SEGMENT_IDS) {
      db.run(
        `INSERT INTO segment_states (product_id, segment_id, active_customers, leads_milli, mrr_cents, churn_carry_milli)
         VALUES (?, ?, ?, ?, ?, ?)`,
        p.id,
        s,
        p.customers[s],
        p.acquireCarryMilli[s],
        p.status === 'live' ? p.customers[s] * p.priceCents : 0,
        p.churnCarryMilli[s],
      );
    }
  }
  const tick = state.day * 24;
  const rankings = computeRankings(state);
  db.run('DELETE FROM rankings_daily WHERE tick = ?', tick);
  for (const r of rankings.overall) {
    db.run(
      'INSERT INTO rankings_daily (tick, participant_id, rank, score, breakdown_json) VALUES (?, ?, ?, ?, ?)',
      tick,
      r.participantId,
      r.rank,
      Math.max(0, Math.min(1000, r.score)),
      JSON.stringify({ valuationCents: r.valuationCents, mrrCents: r.mrrCents, marketShareBp: r.marketShareBp, status: r.status }),
    );
  }
  logNews(db, state);
}

/** Appends news the log has not seen yet (same-day items are matched by text). */
function logNews(db: SqlClient, state: SeasonState): void {
  const last = db.get<{ t: number | null }>("SELECT MAX(tick) AS t FROM events_log WHERE kind = 'news'")?.t ?? -1;
  const seen = new Set(db.all<{ payload_json: string }>("SELECT payload_json FROM events_log WHERE kind = 'news' AND tick = ?", last).map((r) => r.payload_json));
  for (const item of state.news) {
    const tick = item.day * 24;
    if (tick < last) continue;
    const payload = JSON.stringify({ text: item.text });
    if (tick === last && seen.has(payload)) continue;
    db.run("INSERT INTO events_log (tick, kind, subject_id, payload_json) VALUES (?, 'news', NULL, ?)", tick, payload);
  }
}

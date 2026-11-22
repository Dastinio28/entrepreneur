/**
 * Seats (ECONOMY_RULES 31): a season keeps exactly 8 companies. Unclaimed human seats become AI
 * stand-ins when the registration window closes; claimed seats stay human; no AI is ever removed.
 */
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';
import { buildView } from '../../server/src/networking/view.ts';
import { fillOpenSeats, seatStatus } from '../../server/src/simulation/season/engine.ts';
import { createSeason } from '../../server/src/simulation/season/engine.ts';
import { runAiAgents } from '../../server/src/ai/agent.ts';
import { stepDay } from '../../server/src/simulation/season/engine.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];
afterEach(async () => {
  for (const s of servers.splice(0)) await s.stop().catch(() => undefined);
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

describe('seats and AI stand-ins', () => {
  it('seat status counts claimed humans, open seats and AI', () => {
    const s = createSeason({ seasonId: 's', seed: 'seats-1', humans: [{ id: 'seat1', name: 'a' }, { id: 'seat2', name: 'b' }, { id: 'seat3', name: 'c' }] });
    expect(seatStatus(s, (id) => id === 'seat1')).toEqual({ total: 8, humans: 1, ai: 5, open: 2, registrationEndsDay: 14 });
  });

  it('does nothing while the registration window is open', () => {
    const s = createSeason({ seasonId: 's', seed: 'seats-2', humans: [{ id: 'seat1', name: 'a' }, { id: 'seat2', name: 'b' }] });
    s.day = 13;
    expect(fillOpenSeats(s, () => false)).toEqual([]);
    expect(s.participants.filter((p) => p.kind === 'human')).toHaveLength(2);
  });

  it('keeps every seat open after the window until a first human joins, then fills the others', () => {
    const s = createSeason({ seasonId: 's', seed: 'seats-late', humans: [{ id: 'seat1', name: 'a' }, { id: 'seat2', name: 'b' }, { id: 'seat3', name: 'c' }] });
    s.day = 40;
    expect(fillOpenSeats(s, () => false)).toEqual([]);
    expect(seatStatus(s, () => false).open).toBe(3);
    expect(fillOpenSeats(s, (id) => id === 'seat2')).toEqual(['seat1', 'seat3']);
    expect(seatStatus(s, (id) => id === 'seat2')).toMatchObject({ total: 8, humans: 1, ai: 7, open: 0 });
  });

  it('turns unclaimed seats into AI stand-ins that found a company, and keeps claimed seats human', () => {
    const s = createSeason({ seasonId: 's', seed: 'seats-3', humans: [{ id: 'seat1', name: 'Ada' }, { id: 'seat2', name: 'b' }, { id: 'seat3', name: 'c' }], lengthDays: 120 });
    const claimed = (id: string) => id === 'seat1';
    while (s.day < 14) {
      expect(fillOpenSeats(s, claimed)).toEqual([]);
      runAiAgents(s);
      stepDay(s);
    }
    expect(s.companies).toHaveLength(5);
    expect(fillOpenSeats(s, claimed)).toEqual(['seat2', 'seat3']);
    expect(fillOpenSeats(s, claimed)).toEqual([]); // idempotent
    for (let i = 0; i < 14; i++) {
      runAiAgents(s);
      stepDay(s);
    }
    // 5 AI + 2 stand-ins; the claimed human has not founded a company yet.
    expect(s.companies).toHaveLength(7);
    const seat1 = s.participants.find((p) => p.id === 'seat1')!;
    expect(seat1.kind).toBe('human');
    expect(seat1.name).toBe('Ada');
    const standIns = s.participants.filter((p) => p.standInActive);
    expect(standIns.map((p) => p.id)).toEqual(['seat2', 'seat3']);
    for (const p of standIns) {
      expect(p.kind).toBe('ai');
      expect(p.aiProfileId).not.toBeNull();
      expect(s.companies.some((c) => c.ownerId === p.id)).toBe(true);
    }
    // names stay unique across the season
    expect(new Set(s.participants.map((p) => p.aiCompanyName ?? p.name)).size).toBe(8);
  });

  it('a server season with one human reaches 8 companies once the window has closed, and the view reports it', () => {
    const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-seats-'));
    dirs.push(dir);
    const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 3, seasonLengthDays: 720 });
    servers.push(server);
    const login = server.login('Ada', 'ada-secret-123');
    expect(login.ok).toBe(true);
    const runtime = server.runtime;
    const view = (pid: string) => buildView(runtime.season, pid, (id) => runtime.displayName(id), runtime.archivedSeasons()) as { seats: { total: number; humans: number; ai: number; open: number; registrationEndsDay: number }; rules: { seats: { registrationDays: number } } };
    expect(view('seat1').seats).toEqual({ total: 8, humans: 1, ai: 5, open: 2, registrationEndsDay: 14 });
    server.advanceDays(10);
    expect(view('seat1').seats.open).toBe(2);
    server.advanceDays(30);
    expect(view('seat1').seats).toEqual({ total: 8, humans: 1, ai: 7, open: 0, registrationEndsDay: 14 });
    expect(view('seat1').rules.seats.registrationDays).toBe(14);
    // 7 AI companies exist; the human has not founded one. A second human arriving now finds no seat.
    expect(runtime.season.companies).toHaveLength(7);
    expect(server.login('Late', 'late-secret-123').ok).toBe(false);
    // the human founds a company: 8 competitors
    const created = runtime.submitCommand('seat1', 'c1', { type: 'CREATE_COMPANY', name: 'Ada Inc', contributionCents: 500_000 });
    expect(created.result.ok).toBe(true);
    expect(runtime.season.companies).toHaveLength(8);
  });

  it('season history matches on the account id when the participant has one, on the name otherwise', () => {
    const s = createSeason({ seasonId: 's', seed: 'history', humans: [{ id: 'seat1', name: 'Ada' }] });
    const archive = [
      { seasonId: 'season_1', name: 'Season 1', endedDay: 720, competitors: 8, rankings: [{ kind: 'human', accountId: 'acc-1', participantName: 'Old name', rank: 2, score: 700, companyName: 'A' }] },
      { seasonId: 'season_2', name: 'Season 2', endedDay: 720, competitors: 8, rankings: [{ kind: 'human', participantName: 'Ada', rank: 5, score: 400, companyName: 'B' }] },
    ];
    const history = (accountId?: string) => {
      if (accountId !== undefined) s.participants[0]!.accountId = accountId;
      return (buildView(s, 'seat1', () => undefined, archive) as { seasonHistory: { seasonId: string }[] }).seasonHistory.map((h) => h.seasonId);
    };
    expect(history()).toEqual(['season_2']); // legacy: by name
    expect(history('acc-1')).toEqual(['season_2', 'season_1']); // newest first: season 1 by account id, season 2 (no account on the row) by name
  });

  it('view.rules carries the limits the handlers enforce', () => {
    const s = createSeason({ seasonId: 's', seed: 'rules', humans: [{ id: 'seat1', name: 'a' }] });
    const view = buildView(s, 'seat1', () => undefined, []) as { rules: Record<string, any> };
    expect(view.rules.company).toEqual({ incorporationFeeCents: 25_000, minCapitalCents: 25_100 });
    expect(view.rules.loans.minPrincipalCents).toBe(100_000);
    expect(view.rules.loans.maxPrincipalCents).toBe(10_000_000);
    expect(view.rules.loans.termMonths).toEqual([24]);
    expect(view.rules.loans.annualRateBp).toBe(800);
    expect(view.rules.outsourcing.maxMonthlyCents).toBe(2_000_000);
    expect(view.rules.outsourcing.tiers).toEqual([
      { upToPoints: 100, upToMonthlyBudgetCents: 300_000, centsPerPoint: 3000 },
      { upToPoints: null, upToMonthlyBudgetCents: null, centsPerPoint: 4500 },
    ]);
  });
});

/**
 * Season runtime: owns the running season, its SQLite store and the global store. It advances the
 * authoritative clock one game hour at a time (AI routines and social AI every hour, AI business
 * decisions and the simulation day on the last hour), writes snapshots and backups,
 * applies commands through the write-ahead log and rolls over to the next season when one ends.
 * Transport (HTTP, WebSocket) lives elsewhere and only calls this class.
 */
import { randomUUID } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { runSeasonHour } from '../ai/season-hour.ts';
import type { CommandSource } from '../../../shared/constants/command-types.ts';
import { GlobalStore, importLegacyJson } from '../persistence/global-store.ts';
import type { LocalAccount } from '../persistence/global-store.ts';
import { recoverSeason, SeasonStore } from '../persistence/season-store.ts';
import { applyCommand, createSeason, fillOpenSeats } from '../simulation/season/engine.ts';
import type { CommandResult } from '../simulation/season/engine.ts';
import { computeRankings } from '../simulation/season/ranking.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { withMessage } from './command-result.ts';
import { seasonLabel } from './view.ts';

export interface RuntimeOptions {
  readonly dataDir: string;
  readonly humanSeats: number;
  readonly seasonLengthDays: number;
  /** Write a snapshot every N game days (default 1: every day, as in ARCHITECTURE.md). */
  readonly snapshotEveryDays?: number;
  /** Rotate the database backups every N game days (default 30, one game month). */
  readonly backupEveryDays?: number;
  /** Wall clock in epoch ms; only used for timestamps in the databases, never by the simulation. */
  readonly now?: () => number;
  /** Game days during which humans may claim seats before AI stand-ins take the rest (default 14). */
  readonly registrationDays?: number;
}

export interface RuntimeEvents {
  /** Called after every simulated day, with the season already persisted. */
  readonly onStep: () => void;
  /** Called after a finished season was archived and the next one created. */
  readonly onSeasonRolled: (endedSeasonId: string) => void;
  /** Called after every game hour that did not end a day (light clock updates). */
  readonly onHour?: () => void;
  /** Called before every game hour is simulated (the world layer writes derived activities here). */
  readonly beforeHour?: () => void;
}

export interface CommandOutcome {
  readonly commandId: string;
  /** The command type ("UNKNOWN" when the payload had none). */
  readonly type: string;
  readonly status: 'accepted' | 'rejected' | 'duplicate';
  readonly result: CommandResult;
  readonly sequence: number;
  readonly appliedAfterTick: number;
}

export class SeasonRuntime {
  readonly options: RuntimeOptions;
  readonly global: GlobalStore;
  season!: SeasonState;
  store!: SeasonStore;
  /** What recovery found at start-up (empty when the season was created fresh). */
  readonly bootNotes: string[] = [];
  private accounts: LocalAccount[] = [];
  private archive: unknown[] = [];
  private readonly closing: Promise<void>[] = [];
  private readonly events: RuntimeEvents;
  private readonly now: () => number;

  constructor(options: RuntimeOptions, events: RuntimeEvents) {
    this.options = options;
    this.events = events;
    this.now = options.now ?? Date.now;
    mkdirSync(join(options.dataDir, 'seasons'), { recursive: true });
    this.global = new GlobalStore(join(options.dataDir, 'global.sqlite'), this.now());
    const legacy = importLegacyJson(options.dataDir, this.global, this.now());
    if (legacy.imported.length > 0) this.bootNotes.push(`Imported legacy JSON files: ${legacy.imported.join(', ')}`);
    if (legacy.season !== undefined) {
      this.season = legacy.season;
      this.store = SeasonStore.create(this.seasonPath(legacy.season.seasonId), legacy.season, { humanSeats: String(options.humanSeats) }, this.now());
      this.global.setMeta('current_season', legacy.season.seasonId);
    }
    if (legacy.season === undefined && !this.recoverCurrent()) this.startNewSeason();
    this.accounts = this.global.accounts(this.season.seasonId);
    this.archive = this.global.archivedSeasons();
  }

  private seasonPath(seasonId: string): string {
    return join(this.options.dataDir, 'seasons', `${seasonId}.sqlite`);
  }

  private recoverCurrent(): boolean {
    const id = this.global.getMeta('current_season');
    if (id === undefined) return false;
    const recovery = recoverSeason(this.seasonPath(id), this.now());
    if (recovery === undefined || recovery.state.status !== 'running') {
      void recovery?.store.close();
      return false;
    }
    this.season = recovery.state;
    this.store = recovery.store;
    this.bootNotes.push(`Recovered ${id} from ${recovery.source} at day ${recovery.state.day} (+${recovery.replayedCommands} replayed commands)`, ...recovery.warnings);
    return true;
  }

  /** Creates a season with the human seats reserved up front; AI fills the rest of the 8 seats. */
  startNewSeason(): void {
    const n = this.global.nextSeasonNumber();
    const humans = Array.from({ length: this.options.humanSeats }, (_, i) => ({ id: `seat${i + 1}`, name: `Open seat ${i + 1}` }));
    this.season = createSeason({
      seasonId: `season_${n}`,
      seed: `local-${n}`,
      humans,
      lengthDays: this.options.seasonLengthDays,
      ...(this.options.registrationDays === undefined ? {} : { registrationDays: this.options.registrationDays }),
    });
    this.store = SeasonStore.create(this.seasonPath(this.season.seasonId), this.season, { humanSeats: String(this.options.humanSeats) }, this.now());
    this.global.setMeta('current_season', this.season.seasonId);
    this.accounts = [];
  }

  accountList(): readonly LocalAccount[] {
    return this.accounts;
  }

  addAccount(account: LocalAccount): void {
    this.global.addAccount(this.season.seasonId, account, this.now());
    this.accounts.push(account);
  }

  displayName(participantId: string): string | undefined {
    return this.accounts.find((a) => a.participantId === participantId)?.name;
  }

  archivedSeasons(): unknown[] {
    return this.archive;
  }

  /** The current tick: `day * 24 + hour`. */
  get tick(): number {
    return this.season.day * 24 + (this.season.hour ?? 0);
  }

  /**
   * Advances the authoritative clock by one game hour (runSeasonHour: AI routines, social AI, AI
   * business decisions and the day step on the last hour). Day boundaries persist, back up, archive
   * and roll over exactly as before; other hours only notify `onHour`.
   */
  advanceHour(): void {
    if (this.season.status !== 'running') return;
    this.events.beforeHour?.();
    const dayBefore = this.season.day;
    runSeasonHour(this.season, {
      // Once the registration window is over, seats nobody claimed become AI stand-ins (seats.ts).
      beforeDayStep: () => fillOpenSeats(this.season, (id) => this.accounts.some((a) => a.participantId === id)),
    });
    if (this.season.day === dayBefore) {
      this.events.onHour?.();
      return;
    }
    const every = this.options.snapshotEveryDays ?? 1;
    const backupEvery = this.options.backupEveryDays ?? 30;
    const ended = (this.season.status as string) === 'ended';
    if (ended || this.season.day % every === 0) this.store.snapshot(this.season, this.now());
    if (this.season.day % backupEvery === 0) void this.store.backup().catch((error: unknown) => this.bootNotes.push(`Backup failed: ${String(error)}`));
    // The archive is written before the last push, so the final view already lists the season just ended.
    if (ended) this.archiveFinished();
    this.events.onStep();
    if (ended) this.rollToNextSeason();
  }

  /** Advances whole game days (tests, tools): hours run until `days` day boundaries have passed. */
  advanceDays(days: number): void {
    for (let i = 0; i < days; i++) {
      const season = this.season;
      const day = season.day;
      while (this.season === season && season.status === 'running' && season.day === day) this.advanceHour();
      if (this.season !== season) break;
    }
  }

  /** Stores the final rankings of the season that just ended in the global archive. */
  private archiveFinished(): void {
    const finished = this.season;
    const rankings = computeRankings(finished);
    const names = new Map(this.accounts.map((a) => [a.participantId, a.name]));
    const archived = {
      seasonId: finished.seasonId,
      name: seasonLabel(finished.seasonId),
      endedDay: finished.day,
      competitors: rankings.overall.length,
      rankings: rankings.overall.map((r) => {
        const accountId = finished.participants.find((p) => p.id === r.participantId)?.accountId;
        return { ...r, participantName: names.get(r.participantId) ?? r.participantName, ...(accountId === undefined ? {} : { accountId }) };
      }),
      secondary: rankings.secondary,
    };
    this.global.archiveSeason(archived, this.now());
    this.archive = this.global.archivedSeasons();
  }

  private rollToNextSeason(): void {
    const finishedId = this.season.seasonId;
    const oldStore = this.store;
    this.closing.push(oldStore.backup().then(() => oldStore.close(), () => oldStore.close()));
    this.startNewSeason();
    this.events.onSeasonRolled(finishedId);
  }

  /**
   * Write-ahead command processing: a retried command id returns the stored result; otherwise the
   * command is logged, applied, and its outcome stored.
   */
  submitCommand(participantId: string, commandId: string | undefined, raw: unknown, source: CommandSource = 'human'): CommandOutcome {
    const id = commandId ?? `${source === 'system' ? 'sys' : 'http'}-${randomUUID()}`;
    const tick = this.tick;
    const prior = this.store.findCommand(participantId, id);
    const type = typeof (raw as { type?: unknown } | null)?.type === 'string' ? ((raw as { type: string }).type) : 'UNKNOWN';
    if (prior !== undefined) {
      return { commandId: id, type, status: 'duplicate', result: withMessage(type, prior.result ?? { ok: true }), sequence: prior.sequence, appliedAfterTick: prior.tick };
    }
    const sequence = this.store.appendCommand({ id, participantId, payload: raw, tick, nowMs: this.now(), source });
    let result: CommandResult;
    try {
      result = applyCommand(this.season, participantId, raw, source);
    } catch {
      result = { ok: false, code: 'INTERNAL_ERROR', message: 'The command had no effect' };
    }
    result = withMessage(type, result);
    this.store.finishCommand(sequence, result);
    return { commandId: id, type, status: result.ok ? 'accepted' : 'rejected', result, sequence, appliedAfterTick: tick };
  }

  async close(): Promise<void> {
    this.store.snapshot(this.season, this.now());
    await this.store.backup().catch(() => undefined);
    await this.store.close();
    await Promise.all(this.closing);
    this.global.close();
  }
}

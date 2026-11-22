/**
 * The world layer of the WebSocket gateway (MULTIPLAYER 13-15): presence relay and validation, taxi
 * travel, proximity chat and private messages with the word filter, emotes, block and mute lists,
 * location gates for human commands, and the system FOUNDER_ACTIVITY commands that write the derived
 * activity into the season. The transport (frames, sequence numbers, connections) stays in
 * ws-gateway.ts; this class only sees participant ids.
 */
import { PROTOCOL_LIMITS } from '../../../../shared/schemas/protocol/messages.ts';
import type { ClientMessageMap, ProtocolErrorCode } from '../../../../shared/schemas/protocol/messages.ts';
import type { CommandResult } from '../../simulation/season/command-types.ts';
import { founderOf, homeSlotOf } from '../../simulation/season/founder-needs.ts';
import { knowEachOther } from '../../simulation/season/social-state.ts';
import { cityLayout } from '../../simulation/world/world-data.ts';
import { TokenBucket } from '../rate-limit.ts';
import type { SeasonRuntime } from '../season-runtime.ts';
import { filterChat } from './chat-filter.ts';
import { clockPayload, gameHoursNow } from './clock.ts';
import type { ClockSource } from './clock.ts';
import { checkGates } from './gates.ts';
import { PresenceService } from './presence-service.ts';
import type { Correction } from './presence-service.ts';
import { SocialLists } from './social-lists.ts';

/** What the world layer may do with connections. */
export interface WorldOutlet {
  /** Sends a frame to the participant's connection, if online. */
  send(participantId: string, type: string, payload: Record<string, unknown>): void;
  error(participantId: string, code: ProtocolErrorCode, message: string, refSeq?: number): void;
  /** Participants with an authenticated connection. */
  onlineIds(): string[];
  /** Pushes a fresh full view to one participant (after a block or mute). */
  refresh(participantId: string): void;
}

export interface WorldOptions {
  readonly runtime: () => SeasonRuntime;
  readonly clock: () => ClockSource;
  readonly outlet: WorldOutlet;
  readonly now?: () => number;
  /** Location gates for human seats (ENTREPRENEUR_WORLD_GATES; off in test helpers). */
  readonly worldGates: boolean;
  /** Presence broadcast period in ms; 0 = only on demand (tests call `broadcastPresence`). */
  readonly broadcastMs: number;
}

/** Activities that flip with every step; written at hour boundaries only, not on each sample. */
const MINOR = new Set(['commuting', 'idle', 'socialising']);

export class WorldGateway {
  readonly presence: PresenceService;
  lists: SocialLists;
  private readonly options: WorldOptions;
  private readonly now: () => number;
  private readonly buckets = new Map<string, TokenBucket>();
  private timer: NodeJS.Timeout | undefined;
  private chatSeq = 0;

  constructor(options: WorldOptions) {
    this.options = options;
    this.now = options.now ?? Date.now;
    const runtime = options.runtime;
    this.presence = new PresenceService({
      season: () => runtime().season,
      displayName: (id) => runtime().displayName(id),
      isClaimed: (id) => runtime().accountList().some((a) => a.participantId === id),
      gameHours: () => gameHoursNow(runtime().season, options.clock(), this.now()),
      now: this.now,
    });
    this.lists = new SocialLists(runtime().global.db, runtime().season.seasonId, this.now);
  }

  start(): void {
    if (this.options.broadcastMs <= 0 || this.timer !== undefined) return;
    this.timer = setInterval(() => this.broadcastPresence(), this.options.broadcastMs);
    this.timer.unref();
  }

  stop(): void {
    if (this.timer !== undefined) clearInterval(this.timer);
    this.timer = undefined;
  }

  seasonRolled(): void {
    this.presence.reset();
    this.buckets.clear();
    this.lists.switchSeason(this.options.runtime().season.seasonId);
  }

  private bucket(pid: string, kind: 'presence' | 'chat' | 'emote'): TokenBucket {
    const key = `${kind}:${pid}`;
    let b = this.buckets.get(key);
    if (b === undefined) {
      const L = PROTOCOL_LIMITS;
      b = kind === 'presence' ? new TokenBucket(L.presenceBurst, L.presencePerSecond, this.now) : kind === 'chat' ? new TokenBucket(L.chatBurst, L.chatPerSecond, this.now) : new TokenBucket(L.emoteBurst, L.emotePerSecond, this.now);
      this.buckets.set(key, b);
    }
    return b;
  }

  you(pid: string): { participantId: string; homeSlot: number } {
    return { participantId: pid, homeSlot: homeSlotOf(this.options.runtime().season, pid) };
  }

  socialExtras(pid: string): { blocked: string[]; muted: string[] } {
    return { blocked: this.lists.list(pid, 'block'), muted: this.lists.list(pid, 'mute') };
  }

  clock(): Record<string, unknown> {
    return { ...clockPayload(this.options.runtime().season, this.options.clock(), this.now()) };
  }

  onHello(pid: string): void {
    this.presence.connect(pid);
    this.reconcile(pid, true);
  }

  onDrop(pid: string): void {
    this.presence.disconnect(pid);
    this.reconcile(pid, true);
  }

  private correct(pid: string, c: Correction): void {
    this.options.outlet.send(pid, 'presence_correction', { x: c.x, z: c.z, reason: c.reason });
  }

  onPresence(pid: string, payload: ClientMessageMap['presence']): void {
    if (!this.bucket(pid, 'presence').take()) return; // over 15/s: dropped silently
    const correction = this.presence.update(pid, payload);
    if (correction !== undefined) this.correct(pid, correction);
    this.reconcile(pid, false);
  }

  onTravel(pid: string, payload: ClientMessageMap['travel']): void {
    this.correct(pid, this.presence.travel(pid, payload.standId));
    this.reconcile(pid, false);
  }

  /** Writes the derived activity into the season when it changed (system FOUNDER_ACTIVITY). */
  reconcile(pid: string, all: boolean): void {
    const runtime = this.options.runtime();
    const state = runtime.season;
    const p = state.participants.find((x) => x.id === pid);
    if (p === undefined || p.kind !== 'human' || state.status !== 'running') return;
    const derived = this.presence.derived(pid);
    const f = founderOf(state, pid);
    const current = { activity: f?.activity ?? 'sleeping', placeId: f?.placeId ?? null };
    if (derived.activity === current.activity && derived.placeId === current.placeId) return;
    if (!all && derived.placeId === current.placeId && MINOR.has(derived.activity) && MINOR.has(current.activity)) return;
    if (derived.activity === 'burnout') return; // the simulation already holds the burnout
    runtime.submitCommand(pid, undefined, { type: 'FOUNDER_ACTIVITY', activity: derived.activity, placeId: derived.placeId }, 'system');
  }

  /** Before every game hour: every claimed human seat's activity is brought up to date. */
  reconcileAll(): void {
    const runtime = this.options.runtime();
    for (const a of runtime.accountList()) this.reconcile(a.participantId, true);
  }

  /** Location and proximity gates for a human command; undefined when the command may go through. */
  gate(pid: string, type: string, payload: Readonly<Record<string, unknown>>): CommandResult | undefined {
    const p = this.options.runtime().season.participants.find((x) => x.id === pid);
    if (p === undefined || p.kind !== 'human') return undefined;
    const lists = this.lists;
    const refused = checkGates({
      type,
      payload,
      actorId: pid,
      actor: { ...(this.presence.positionOf(pid) ?? { x: 0, z: 0, online: false }), online: this.presence.isOnline(pid) },
      positionOf: (id) => this.presence.positionOf(id),
      blockedEitherWay: (a, b) => lists.blockedEitherWay(a, b),
    });
    if (refused === undefined || refused.ok) return undefined;
    // With the world gates off (tests, ENTREPRENEUR_WORLD_GATES=0) only the block rule still applies.
    return this.options.worldGates || refused.code === 'BLOCKED' ? refused : undefined;
  }

  private nameOf(pid: string): string {
    const runtime = this.options.runtime();
    return runtime.displayName(pid) ?? runtime.season.participants.find((p) => p.id === pid)?.name ?? pid;
  }

  /** Online humans within the chat radius of a participant (the participant included). */
  private hearers(pid: string): string[] {
    const me = this.presence.positionOf(pid);
    if (me === undefined) return [pid];
    const radius = cityLayout().movement.chatRadius;
    return this.options.outlet.onlineIds().filter((id) => {
      if (id === pid) return true;
      const pos = this.presence.positionOf(id);
      return pos !== undefined && Math.hypot(pos.x - me.x, pos.z - me.z) <= radius;
    });
  }

  onChat(pid: string, payload: ClientMessageMap['chat'], seq: number): void {
    if (!this.bucket(pid, 'chat').take()) return this.options.outlet.error(pid, 'RATE_LIMITED', 'One message per second', seq);
    const text = filterChat(payload.text);
    if (text === '') return this.options.outlet.error(pid, 'INVALID_PAYLOAD', 'Empty message', seq);
    const state = this.options.runtime().season;
    this.chatSeq += 1;
    const base = { id: `chat_${this.chatSeq}`, from: pid, fromName: this.nameOf(pid), text, sentAtMs: this.now() };
    if (payload.to !== undefined) {
      const to = payload.to;
      if (to === pid || !state.participants.some((p) => p.id === to)) return this.options.outlet.error(pid, 'CHAT_NOT_ALLOWED', 'Unknown recipient', seq);
      if (this.lists.blockedEitherWay(pid, to)) return this.options.outlet.error(pid, 'BLOCKED', 'One of you blocked the other', seq);
      if (!knowEachOther(state, pid, to)) return this.options.outlet.error(pid, 'CHAT_NOT_ALLOWED', 'Private messages are for friends and acquaintances', seq);
      const message = { ...base, scope: 'private', to };
      if (this.lists.hearsChatFrom(to, pid)) this.options.outlet.send(to, 'chat_message', message);
      this.options.outlet.send(pid, 'chat_message', message);
      return;
    }
    const message = { ...base, scope: 'local' };
    for (const id of this.hearers(pid)) if (id === pid || this.lists.hearsChatFrom(id, pid)) this.options.outlet.send(id, 'chat_message', message);
  }

  onEmote(pid: string, payload: ClientMessageMap['emote'], seq: number): void {
    if (!this.bucket(pid, 'emote').take()) return this.options.outlet.error(pid, 'RATE_LIMITED', 'One emote per second', seq);
    for (const id of this.hearers(pid)) if (id === pid || !this.lists.blockedEitherWay(id, pid)) this.options.outlet.send(id, 'emote', { from: pid, id: payload.id });
  }

  onList(pid: string, kind: 'block' | 'mute', payload: ClientMessageMap['block'], seq: number): void {
    const state = this.options.runtime().season;
    if (payload.participantId === pid || !state.participants.some((p) => p.id === payload.participantId)) {
      return this.options.outlet.error(pid, 'INVALID_PAYLOAD', 'Unknown founder', seq);
    }
    this.lists.set(pid, payload.participantId, kind, payload.on);
    this.options.outlet.refresh(pid);
  }

  /** `presence_update` to every connected player: the full list (clients interpolate with serverTimeMs). */
  broadcastPresence(): void {
    const online = this.options.outlet.onlineIds();
    if (online.length === 0) return;
    const payload = { serverTimeMs: this.now(), clock: this.clock(), full: true, players: this.presence.players() };
    for (const id of online) this.options.outlet.send(id, 'presence_update', payload);
  }
}

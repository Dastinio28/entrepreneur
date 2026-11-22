/**
 * Live presence of every founder (MULTIPLAYER 13). Humans: validated samples from their client
 * (bounds, speed, furniture, taxi). AI founders: positions computed from the founder state and the
 * deterministic routine. Offline humans and sleeping founders are listed at home, asleep.
 */
import { founderOf, homeSlotOf, inBurnout } from '../../simulation/season/founder-needs.ts';
import { knowEachOther } from '../../simulation/season/social-state.ts';
import type { SeasonState } from '../../simulation/season/state.ts';
import { cityLayout, districtAt, homeOfSlot } from '../../simulation/world/world-data.ts';
import { deriveActivity } from './activity.ts';
import type { DerivedActivity } from './activity.ts';
import { npcPose } from './npc-positions.ts';
import { checkMove, dropOffPoint, nearFurniture, nearHome, standById, standNear } from './presence-rules.ts';
import type { Point } from './presence-rules.ts';

export type Anim = 'idle' | 'walk' | 'run' | 'sit' | 'sleep';
export type At = '' | 'desk' | 'bed';

export interface PresenceSample {
  readonly x: number;
  readonly z: number;
  readonly yaw: number;
  readonly anim: Anim;
  readonly at?: At | undefined;
}

interface HumanRecord {
  x: number;
  z: number;
  yaw: number;
  anim: Anim;
  at: At;
  online: boolean;
  /** Time of the last accepted sample (speed check). */
  lastMs: number;
  lastMoveMs: number;
  /** Connected but no sample accepted yet: the first one may be anywhere near home. */
  fresh: boolean;
}

export interface Correction {
  readonly x: number;
  readonly z: number;
  readonly reason: string;
}

export interface PlayerEntry {
  readonly id: string;
  readonly name: string;
  readonly kind: 'human' | 'ai';
  readonly x: number;
  readonly z: number;
  readonly yaw: number;
  readonly anim: string;
  readonly district: string;
  readonly activity: string;
  readonly online: boolean;
  readonly homeSlot: number;
  readonly company?: string;
}

export interface PresenceDeps {
  readonly season: () => SeasonState;
  readonly displayName: (participantId: string) => string | undefined;
  /** Whether a human seat is held by an account (unclaimed seats are not shown). */
  readonly isClaimed: (participantId: string) => boolean;
  /** Fractional game hours since the season began. */
  readonly gameHours: () => number;
  readonly now: () => number;
}

const MOVING_MS = 1500;

export class PresenceService {
  private readonly deps: PresenceDeps;
  private records = new Map<string, HumanRecord>();

  constructor(deps: PresenceDeps) {
    this.deps = deps;
  }

  reset(): void {
    this.records.clear();
  }

  private homeSlot(pid: string): number {
    return homeSlotOf(this.deps.season(), pid);
  }

  private record(pid: string): HumanRecord {
    let r = this.records.get(pid);
    if (r === undefined) {
      const bed = homeOfSlot(this.homeSlot(pid)).bed;
      r = { x: bed.x, z: bed.z, yaw: 0, anim: 'sleep', at: 'bed', online: false, lastMs: 0, lastMoveMs: 0, fresh: true };
      this.records.set(pid, r);
    }
    return r;
  }

  connect(pid: string): void {
    const r = this.record(pid);
    const door = homeOfSlot(this.homeSlot(pid)).door;
    Object.assign(r, { x: door.x, z: door.z, anim: 'idle', at: '', online: true, lastMs: this.deps.now(), fresh: true });
  }

  /** An offline founder is asleep in their bed at home. */
  disconnect(pid: string): void {
    const r = this.record(pid);
    const bed = homeOfSlot(this.homeSlot(pid)).bed;
    Object.assign(r, { x: bed.x, z: bed.z, anim: 'sleep', at: 'bed', online: false });
  }

  isOnline(pid: string): boolean {
    return this.records.get(pid)?.online ?? false;
  }

  /** Applies one sample; returns the correction to send when the server did not accept it as is. */
  update(pid: string, s: PresenceSample): Correction | undefined {
    const r = this.record(pid);
    const now = this.deps.now();
    const slot = this.homeSlot(pid);
    let correction: Correction | undefined;
    let x = s.x;
    let z = s.z;
    if (r.fresh && nearHome(slot, s)) {
      r.fresh = false;
    } else {
      const verdict = checkMove(r, r.lastMs, s, now);
      x = verdict.x;
      z = verdict.z;
      if (verdict.kind !== 'accept') correction = { x, z, reason: verdict.reason };
      r.fresh = false;
    }
    let at: At = s.at ?? '';
    if (at !== '' && !nearFurniture(slot, at, { x, z })) {
      at = '';
      correction ??= { x, z, reason: 'too_far_from_furniture' };
    }
    if (Math.hypot(x - r.x, z - r.z) > 0.05 || s.anim === 'walk' || s.anim === 'run') r.lastMoveMs = now;
    Object.assign(r, { x, z, yaw: s.yaw, anim: s.anim, at, online: true, lastMs: now });
    return correction;
  }

  /** Taxi: from within reach of a stand to the target stand. Returns the correction to send. */
  travel(pid: string, standId: string): Correction {
    const r = this.record(pid);
    const target = standById(standId);
    if (target === undefined) return { x: r.x, z: r.z, reason: 'unknown_stand' };
    if (standNear(r) === undefined) return { x: r.x, z: r.z, reason: 'too_far_from_stand' };
    const drop = dropOffPoint(target);
    Object.assign(r, { x: drop.x, z: drop.z, at: '', anim: 'idle', lastMs: this.deps.now() });
    return { x: drop.x, z: drop.z, reason: 'taxi' };
  }

  /** Where a founder is now (human sample or AI routine position). */
  positionOf(pid: string): (Point & { readonly online: boolean }) | undefined {
    const state = this.deps.season();
    const p = state.participants.find((x) => x.id === pid);
    if (p === undefined) return undefined;
    if (p.kind === 'human') {
      const r = this.records.get(pid);
      return r === undefined ? undefined : { x: r.x, z: r.z, online: r.online };
    }
    const f = founderOf(state, pid);
    if (f === undefined) return undefined;
    const pose = npcPose(f, state.participants.indexOf(p), state.day, this.deps.gameHours());
    return { x: pose.x, z: pose.z, online: pose.anim !== 'sleep' };
  }

  private nearFriend(pid: string, at: Point): boolean {
    const state = this.deps.season();
    const radius = cityLayout().movement.chatRadius;
    return state.participants.some((o) => {
      if (o.id === pid || !knowEachOther(state, pid, o.id)) return false;
      const pos = this.positionOf(o.id);
      return pos !== undefined && pos.online && Math.hypot(pos.x - at.x, pos.z - at.z) <= radius;
    });
  }

  /** The activity the server derives for a human founder right now. */
  derived(pid: string): DerivedActivity {
    const r = this.record(pid);
    const state = this.deps.season();
    const f = founderOf(state, pid);
    return deriveActivity({
      online: r.online,
      at: r.at,
      x: r.x,
      z: r.z,
      moving: this.deps.now() - r.lastMoveMs < MOVING_MS,
      inBurnout: f !== undefined && inBurnout(state, f),
      nearFriend: r.online && this.nearFriend(pid, r),
    });
  }

  /** Every founder the world shows: claimed human seats and AI founders. */
  players(): PlayerEntry[] {
    const state = this.deps.season();
    const out: PlayerEntry[] = [];
    state.participants.forEach((p, index) => {
      if (p.kind === 'human' && !this.deps.isClaimed(p.id)) return;
      const company = p.companyId === null ? undefined : state.companies.find((c) => c.id === p.companyId);
      const base = { id: p.id, name: this.deps.displayName(p.id) ?? p.name, kind: p.kind, homeSlot: this.homeSlot(p.id), ...(company === undefined ? {} : { company: company.name }) };
      if (p.kind === 'human') {
        const r = this.record(p.id);
        const activity = this.derived(p.id).activity;
        out.push({ ...base, x: r.x, z: r.z, yaw: r.yaw, anim: r.anim, district: districtAt(r.x, r.z), activity, online: r.online });
        return;
      }
      const f = founderOf(state, p.id);
      if (f === undefined) {
        const bed = homeOfSlot(this.homeSlot(p.id)).bed;
        out.push({ ...base, x: bed.x, z: bed.z, yaw: 0, anim: 'sleep', district: districtAt(bed.x, bed.z), activity: 'sleeping', online: false });
        return;
      }
      const pose = npcPose(f, index, state.day, this.deps.gameHours());
      out.push({ ...base, x: pose.x, z: pose.z, yaw: pose.yaw, anim: pose.anim, district: districtAt(pose.x, pose.z), activity: f.activity, online: pose.anim !== 'sleep' });
    });
    return out;
  }
}

/**
 * Location and proximity gates for human seats (MULTIPLAYER 13): a command listed in a place's
 * `gatedCommands` must be given at that place; SOCIAL_INTERACT needs the target within the interact
 * radius (+2 m); social commands from a founder the target blocked are refused. The AI is exempt (it
 * has no avatar to steer; its routine visits the same places for show). Checked from the live presence
 * before the command reaches the simulation, so a refused command is never logged.
 */
import { fail } from '../../simulation/season/command-types.ts';
import type { CommandResult } from '../../simulation/season/command-types.ts';
import { cityLayout, districtById, gatePlaceOf } from '../../simulation/world/world-data.ts';
import type { Point } from './presence-rules.ts';

/** Extra metres around a place's radius where the gate still opens (the counter is a bit wide). */
export const GATE_SLACK_M = 1;
export const INTERACT_SLACK_M = 2;

const VERBS: Readonly<Record<string, string>> = {
  HIRE_CANDIDATE: 'hire',
  MAKE_HIRE_OFFER: 'hire',
  WITHDRAW_HIRE_OFFER: 'manage hiring offers',
  SET_MARKETING_BUDGET: 'change a marketing budget',
  REQUEST_LOAN: 'ask for a loan',
  REQUEST_FINANCING: 'meet investors',
  ACCEPT_OFFER: 'accept an investor offer',
  DECLINE_OFFER: 'answer an investor offer',
  MEET_CLIENTS: 'meet clients',
  SET_OUTSOURCED_DEV_BUDGET: 'order outsourced development',
};

/** Commands a blocked founder may not aim at the founder who blocked them. */
const TARGETED = new Set(['SOCIAL_INTERACT', 'SEND_FRIEND_REQUEST', 'PROPOSE_PARTNERSHIP', 'OFFER_FOUNDER_LOAN', 'MAKE_PEACE']);

export interface GateContext {
  readonly type: string;
  readonly payload: Readonly<Record<string, unknown>>;
  /** Live position of the actor; undefined or offline = not in the world. */
  readonly actor: (Point & { readonly online: boolean }) | undefined;
  readonly positionOf: (participantId: string) => (Point & { readonly online: boolean }) | undefined;
  readonly blockedEitherWay: (a: string, b: string) => boolean;
  readonly actorId: string;
}

export function wrongPlaceMessage(type: string): string {
  const place = gatePlaceOf(type);
  if (place === undefined) return '';
  const district = districtById(place.district)?.name ?? place.district;
  return `Go to the ${place.label} (${district}) to ${VERBS[type] ?? 'do that'}.`;
}

export function checkGates(ctx: GateContext): CommandResult | undefined {
  const target = typeof ctx.payload.targetId === 'string' ? ctx.payload.targetId : undefined;
  if (target !== undefined && TARGETED.has(ctx.type) && ctx.blockedEitherWay(ctx.actorId, target)) return fail('BLOCKED', 'One of you blocked the other');
  const place = gatePlaceOf(ctx.type);
  if (place !== undefined) {
    const here = ctx.actor !== undefined && ctx.actor.online && Math.hypot(ctx.actor.x - place.x, ctx.actor.z - place.z) <= place.radius + GATE_SLACK_M;
    if (!here) return fail('WRONG_PLACE', wrongPlaceMessage(ctx.type));
  }
  if (ctx.type === 'SOCIAL_INTERACT' && target !== undefined) {
    const other = ctx.positionOf(target);
    const reach = cityLayout().movement.interactRadius + INTERACT_SLACK_M;
    const close = ctx.actor !== undefined && ctx.actor.online && other !== undefined && other.online && Math.hypot(ctx.actor.x - other.x, ctx.actor.z - other.z) <= reach;
    if (!close) return fail('TOO_FAR', 'Walk up to that founder first');
  }
  return undefined;
}

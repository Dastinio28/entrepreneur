/**
 * Founder commands: the system-only FOUNDER_ACTIVITY (written by the server from presence or the AI
 * routine, so replays stay deterministic) and MEET_CLIENTS (ECONOMY_RULES 32.5).
 */
import { founderNeeds, placeById } from '../world/world-data.ts';
import type { CommandSource } from '../../../../shared/constants/command-types.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { ensureFounders, founderOf, inBurnout } from './founder-needs.ts';
import type { Company, FounderState, SeasonState } from './state.ts';

type Of<T extends WorldCommand['type']> = Extract<WorldCommand, { type: T }>;

export function founderFor(state: SeasonState, participantId: string): FounderState {
  ensureFounders(state);
  return founderOf(state, participantId)!;
}

/** Refuses founder actions while the founder sleeps or is in burnout. */
export function awakeCheck(state: SeasonState, f: FounderState, who: 'you' | 'target'): CommandResult | undefined {
  if (inBurnout(state, f)) return fail('BURNOUT', who === 'you' ? 'You are recovering from a burnout and must rest at home' : 'That founder is recovering from a burnout');
  if (f.activity === 'sleeping') return fail('FOUNDER_ASLEEP', who === 'you' ? 'You are asleep' : 'That founder is asleep');
  return undefined;
}

export function founderActivity(state: SeasonState, participantId: string, cmd: Of<'FOUNDER_ACTIVITY'>, source: CommandSource): CommandResult {
  if (source !== 'system') return fail('SYSTEM_ONLY', 'The server derives your activity from where you are');
  if (cmd.placeId !== null && placeById(cmd.placeId) === undefined) return fail('UNKNOWN_PLACE', 'Unknown place');
  const f = founderFor(state, participantId);
  if (inBurnout(state, f)) {
    f.activity = 'burnout';
    f.placeId = null;
    return { ok: true, message: 'Resting after a burnout.' };
  }
  f.activity = cmd.activity === 'burnout' ? 'idle' : cmd.activity;
  f.placeId = cmd.placeId;
  return { ok: true, message: 'Activity updated.' };
}

/** Client meetings: costs founder energy, adds one sales manager's capacity for today (once a day). */
export function meetClients(state: SeasonState, participantId: string, company: Company): CommandResult {
  const f = founderFor(state, participantId);
  const asleep = awakeCheck(state, f, 'you');
  if (asleep !== undefined) return asleep;
  if (f.meetClientsDay === state.day) return fail('COOLDOWN', 'You already met clients today');
  const data = founderNeeds();
  f.energy = Math.max(0, f.energy + data.activities.working.energy * data.meetClients.energyHours);
  f.meetClientsDay = state.day;
  return { ok: true, message: `You met prospective clients for ${company.name}. Sales capacity is boosted for today.` };
}

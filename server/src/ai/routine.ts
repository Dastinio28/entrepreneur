/**
 * AI founder routines (AI_DESIGN 10): every game hour each AI founder's activity follows the
 * deterministic schedule of founder-routine.ts, written as a system FOUNDER_ACTIVITY command so it
 * passes the same validation as the activities the server derives for humans.
 */
import { applyCommand } from '../simulation/season/engine.ts';
import { founderOf, inBurnout } from '../simulation/season/founder-needs.ts';
import { aiRoutineAt } from '../simulation/season/founder-routine.ts';
import type { SeasonState } from '../simulation/season/state.ts';

export function runAiRoutines(state: SeasonState): number {
  let changed = 0;
  state.participants.forEach((p, index) => {
    if (p.kind !== 'ai') return;
    const f = founderOf(state, p.id);
    if (f !== undefined && inBurnout(state, f)) return;
    const slot = aiRoutineAt(state.day, state.hour ?? 0, index);
    if (f !== undefined && f.activity === slot.activity && f.placeId === slot.placeId) return;
    if (applyCommand(state, p.id, { type: 'FOUNDER_ACTIVITY', activity: slot.activity, placeId: slot.placeId }, 'system').ok) changed++;
  });
  return changed;
}

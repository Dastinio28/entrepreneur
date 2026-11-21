import type { SeasonPresetId } from '../constants/catalog-ids.ts';
import type { SeasonId, Tick } from './primitives.ts';

export type SeasonStatus = 'scheduled' | 'open' | 'running' | 'ended' | 'archived';

export interface Season {
  readonly id: SeasonId;
  readonly name: string;
  readonly presetId: SeasonPresetId;
  readonly status: SeasonStatus;
  /** Seed string from which every deterministic random stream of the season is derived. */
  readonly seed: string;
  readonly rulesetVersion: string;
  /** Always 0. */
  readonly startTick: Tick;
  readonly endTick: Tick;
  /** Wall-clock start in epoch milliseconds, or null while the season has not started. */
  readonly startedAtMs: number | null;
  /** Real milliseconds per tick; 0 for the programmatic `test` preset. */
  readonly msPerTick: number;
  /** Always 8 in the MVP. */
  readonly maxParticipants: number;
}

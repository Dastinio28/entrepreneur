import type { CompanyId, ParticipantId, SeasonId, Tick } from './primitives.ts';

/** Each component is a 0 to 1000 normalized score. */
export interface ScoreBreakdown {
  readonly founderStakeValue: number;
  readonly profitability: number;
  readonly growth: number;
  readonly marketShare: number;
  readonly financialStability: number;
  readonly sustainability: number;
}

export interface RankingEntry {
  readonly participantId: ParticipantId;
  readonly companyId?: CompanyId;
  readonly rank: number;
  /** Overall score, 0 to 1000. */
  readonly score: number;
  readonly breakdown: ScoreBreakdown;
}

export interface SeasonResult {
  readonly seasonId: SeasonId;
  readonly finalTick: Tick;
  readonly entries: readonly RankingEntry[];
}

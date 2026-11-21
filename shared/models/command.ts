import type { CommandSource, CommandType } from '../constants/command-types.ts';
import type { CommandId, ParticipantId, SeasonId, Tick } from './primitives.ts';

export type CommandStatus = 'accepted' | 'rejected';

export interface Command {
  readonly id: CommandId;
  readonly seasonId: SeasonId;
  readonly participantId: ParticipantId;
  readonly source: CommandSource;
  readonly type: CommandType;
  readonly payload: Readonly<Record<string, unknown>>;
  /** Season-wide arrival sequence number. */
  readonly sequence: number;
  /** The command was applied after this tick completed and before the next one. */
  readonly appliedAfterTick: Tick;
  readonly status: CommandStatus;
  readonly rejectCode?: string;
}

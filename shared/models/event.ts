import type { SegmentId } from '../constants/catalog-ids.ts';
import type { EventId, Tick } from './primitives.ts';

export interface EventInstance {
  readonly id: EventId;
  readonly templateId: string;
  readonly startTick: Tick;
  readonly endTick: Tick;
  readonly targetSegmentId?: SegmentId;
}

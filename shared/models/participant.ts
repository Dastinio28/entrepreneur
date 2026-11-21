import type { AiProfileId } from '../constants/catalog-ids.ts';
import type { CompanyId, EntityId, ParticipantId, UserId } from './primitives.ts';

export type ParticipantKind = 'human' | 'ai';

export interface Participant {
  readonly id: ParticipantId;
  readonly kind: ParticipantKind;
  /** Set for human participants. */
  readonly userId?: UserId;
  /** Set for AI participants. */
  readonly aiProfileId?: AiProfileId;
  readonly displayName: string;
  /** Person entity of the founder. */
  readonly personEntityId: EntityId;
  /** Set once the participant has founded a company. */
  readonly companyId?: CompanyId;
}

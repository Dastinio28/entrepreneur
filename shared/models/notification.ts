/** Participant notifications (docs/MULTIPLAYER.md, message `notification`). */

export const NOTIFICATION_KINDS = [
  'hire_accepted',
  'hire_rejected',
  'hire_expired',
  'payroll_missed',
  'loan_missed',
  'low_runway',
  'insolvency_warning',
  'bankruptcy',
  'investor_offer',
  'investor_offer_expired',
  'event',
  'season_ending',
  'season_ended',
  // Round 4: founder needs and the social layer.
  'burnout',
  'friend_request',
  'partnership',
  'founder_loan',
  'hostile_action',
  'social',
] as const;
export type NotificationKind = (typeof NOTIFICATION_KINDS)[number];

export const NOTIFICATION_SEVERITIES = ['info', 'warning', 'critical'] as const;
export type NotificationSeverity = (typeof NOTIFICATION_SEVERITIES)[number];

/** What a participant sees (and what the `notification` push carries). */
export interface Notification {
  readonly id: string;
  readonly day: number;
  readonly kind: NotificationKind;
  readonly severity: NotificationSeverity;
  readonly title: string;
  readonly body: string;
}

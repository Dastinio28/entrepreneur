/**
 * Participant notifications. Only human participants receive them (AI companies have no screen).
 * A notification is plain state, so it survives snapshots and restarts; the WebSocket gateway pushes
 * the ones a connection has not seen yet, and every view carries the latest few.
 */
import type { Notification, NotificationKind, NotificationSeverity } from '../../../../shared/models/notification.ts';
import { newId } from './helpers.ts';
import { cashOf, monthlyBurnOf, mrrOf } from './queries.ts';
import { CRITICAL_RUNWAY_MONTHS, INSOLVENCY_WARNING_DAYS, LOW_RUNWAY_MONTHS, MAX_NOTIFICATIONS_KEPT, NOTIFICATIONS_IN_VIEW } from './rules.ts';
import { BANKRUPTCY_DAYS } from './rules.ts';
import type { Company, SeasonState, StoredNotification } from './state.ts';

export interface NotificationDraft {
  readonly kind: NotificationKind;
  readonly severity: NotificationSeverity;
  readonly title: string;
  readonly body: string;
}

/** Sequence number encoded in a notification id (`notif_17` → 17); 0 when malformed. */
export function notificationSeq(id: string): number {
  const n = Number(id.slice(id.lastIndexOf('_') + 1));
  return Number.isFinite(n) ? n : 0;
}

export function notify(state: SeasonState, participantId: string, draft: NotificationDraft): void {
  const participant = state.participants.find((p) => p.id === participantId);
  if (participant === undefined || participant.kind !== 'human') return;
  state.notifications.push({ id: newId(state, 'notif'), participantId, day: state.day, ...draft });
  const mine = state.notifications.filter((n) => n.participantId === participantId);
  if (mine.length > MAX_NOTIFICATIONS_KEPT) {
    const drop = new Set(mine.slice(0, mine.length - MAX_NOTIFICATIONS_KEPT).map((n) => n.id));
    state.notifications = state.notifications.filter((n) => !drop.has(n.id));
  }
}

export function notifyCompany(state: SeasonState, company: Company, draft: NotificationDraft): void {
  notify(state, company.ownerId, draft);
}

/** The latest notifications of one participant, newest first, in the shape the client receives. */
export function notificationsOf(state: SeasonState, participantId: string): Notification[] {
  return state.notifications
    .filter((n) => n.participantId === participantId)
    .slice(-NOTIFICATIONS_IN_VIEW)
    .reverse()
    .map(({ id, day, kind, severity, title, body }) => ({ id, day, kind, severity, title, body }));
}

/** Notifications of a participant with a sequence number above `afterSeq`, oldest first (for pushes). */
export function notificationsAfter(state: SeasonState, participantId: string, afterSeq: number): StoredNotification[] {
  return state.notifications.filter((n) => n.participantId === participantId && notificationSeq(n.id) > afterSeq);
}

export function latestNotificationSeq(state: SeasonState, participantId: string): number {
  let max = 0;
  for (const n of state.notifications) if (n.participantId === participantId) max = Math.max(max, notificationSeq(n.id));
  return max;
}

/** Fires an alert at most once per `cooldownDays` for a company. Returns whether it may fire now. */
function cooled(state: SeasonState, company: Company, key: string, cooldownDays: number): boolean {
  company.alertDays ??= {};
  const last = company.alertDays[key];
  if (last !== undefined && state.day - last < cooldownDays) return false;
  company.alertDays[key] = state.day;
  return true;
}

/** Daily health alerts for one active company: runway and overdue payroll. */
export function checkCompanyAlerts(state: SeasonState, company: Company): void {
  if (company.status !== 'active' || state.participants.find((p) => p.id === company.ownerId)?.kind !== 'human') return;
  const net = monthlyBurnOf(state, company) - mrrOf(state, company);
  if (net > 0) {
    const runway = cashOf(state, company.id) / net;
    if (runway < LOW_RUNWAY_MONTHS && cooled(state, company, 'low_runway', 30)) {
      const critical = runway < CRITICAL_RUNWAY_MONTHS;
      notifyCompany(state, company, {
        kind: 'low_runway',
        severity: critical ? 'critical' : 'warning',
        title: critical ? 'Cash is almost gone' : 'Runway is getting short',
        body: `${company.name} has about ${runway.toFixed(1)} months of cash at the current burn. Raise money, cut costs or grow revenue.`,
      });
    }
  }
  if (company.payrollOverdueSinceDay !== null) {
    const overdue = state.day - company.payrollOverdueSinceDay;
    if (overdue >= INSOLVENCY_WARNING_DAYS && cooled(state, company, 'insolvency_warning', 15)) {
      notifyCompany(state, company, {
        kind: 'insolvency_warning',
        severity: 'critical',
        title: 'Insolvency warning',
        body: `Payroll has been overdue for ${overdue} days. ${company.name} goes bankrupt after ${BANKRUPTCY_DAYS} days unless the arrears are paid.`,
      });
    }
  }
}

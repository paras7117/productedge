import crypto from 'node:crypto';
import { config } from './config.ts';
import { getDb, newId } from './db.ts';

export interface CalendarSyncInput {
  bookingId: string;
  action: 'UPSERT' | 'CANCEL';
  title: string;
  startTime: string;
  endTime: string;
  hostEmail: string;
  attendeeEmail: string;
}

export interface CalendarSyncResult {
  status: 'SYNCED' | 'FAILED' | 'CANCELLED';
  calendarEventId: string | null;
  error?: string;
}

export type CalendarSyncProvider = (input: CalendarSyncInput) => Promise<CalendarSyncResult>;

let customCalendarProvider: CalendarSyncProvider | null = null;

export function setCalendarSyncProviderForTests(provider: CalendarSyncProvider | null): void {
  customCalendarProvider = provider;
}

async function defaultCalendarProvider(input: CalendarSyncInput): Promise<CalendarSyncResult> {
  if (config.calendarWebhookUrl) {
    const body = JSON.stringify(input);
    const sig = config.calendarWebhookSecret
      ? crypto.createHmac('sha256', config.calendarWebhookSecret).update(body).digest('hex')
      : '';
    const res = await fetch(config.calendarWebhookUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(sig ? { 'X-Kal-Calendar-Signature': sig } : {}),
      },
      body,
      signal: AbortSignal.timeout(5000),
    });
    if (!res.ok) {
      throw new Error(`Calendar webhook returned HTTP ${res.status}`);
    }
    const json = (await res.json().catch(() => ({}))) as { eventId?: string };
    return {
      status: input.action === 'CANCEL' ? 'CANCELLED' : 'SYNCED',
      calendarEventId: json.eventId || `cal_${input.bookingId}`,
    };
  }

  return {
    status: input.action === 'CANCEL' ? 'CANCELLED' : 'SYNCED',
    calendarEventId: `cal_${input.bookingId}`,
  };
}

export async function syncCalendarSafely(input: CalendarSyncInput): Promise<CalendarSyncResult> {
  const db = getDb();
  const provider = customCalendarProvider || defaultCalendarProvider;
  const now = new Date().toISOString();

  try {
    const result = await provider(input);
    db.prepare('UPDATE bookings SET calendar_sync_status = ?, calendar_event_id = ?, updated_at = ? WHERE id = ?').run(
      result.status,
      result.calendarEventId,
      now,
      input.bookingId
    );
    return result;
  } catch (err) {
    const errMsg = err instanceof Error ? err.message : String(err);
    db.prepare('UPDATE bookings SET calendar_sync_status = ?, updated_at = ? WHERE id = ?').run(
      'FAILED',
      now,
      input.bookingId
    );
    db.prepare(
      `INSERT INTO audit_logs (id, actor_uid, actor_email, action, resource_type, resource_id, details_json, created_at)
       VALUES (?, NULL, 'system@kal.com', 'CALENDAR_SYNC_FAILED', 'booking', ?, ?, ?)`
    ).run(newId('aud'), input.bookingId, JSON.stringify({ action: input.action, error: errMsg }), now);

    return {
      status: 'FAILED',
      calendarEventId: null,
      error: errMsg,
    };
  }
}

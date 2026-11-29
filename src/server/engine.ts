import crypto from 'node:crypto';
import net from 'node:net';
import { getDb, newId, withTransaction } from './db.ts';
import { signActionToken } from './auth.ts';
import { broadcastRealtimeEvent } from './realtime.ts';
import { syncCalendarSafely } from './calendar.ts';
import { dispatchFetchAgent } from './ai.ts';

export class DomainError extends Error {
  statusCode: number;
  code: string;
  constructor(statusCode: number, code: string, message: string) {
    super(message);
    this.statusCode = statusCode;
    this.code = code;
  }
}

export interface EventTypeRow {
  id: string;
  owner_id: string;
  slug: string;
  title: string;
  description: string;
  duration_minutes: number;
  team_name: string;
  team_url: string;
  member_count: number;
  commitment_lead_hours: number;
  reminder_lead_hours: number;
  non_response_policy: 'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY';
  waitlist_accept_minutes: number;
  waitlist_priority_mode: 'FIFO' | 'PRIORITY_FIRST';
  is_active: number;
}

export interface BookingRow {
  id: string;
  event_type_id: string;
  host_id: string;
  attendee_id: string | null;
  attendee_name: string;
  attendee_email: string;
  title: string;
  notes: string;
  start_time: string;
  end_time: string;
  timezone: string;
  status: string;
  commitment_status: string;
  commitment_deadline: string;
  calendar_sync_status: string;
  calendar_event_id: string | null;
  created_at: string;
  updated_at: string;
}

export interface CommitmentRow {
  id: string;
  booking_id: string;
  host_status: string;
  attendee_status: string;
  overall_state: string;
  color_signal: 'YELLOW' | 'GREEN' | 'RED';
  deadline_at: string;
  reminder_sent_at: string | null;
  non_response_policy: string;
  host_responded_at: string | null;
  attendee_responded_at: string | null;
  created_at: string;
  updated_at: string;
}

export function writeAuditLog(
  actorUid: string | null,
  actorEmail: string,
  action: string,
  resourceType: string,
  resourceId: string,
  details: Record<string, unknown>
): void {
  const db = getDb();
  db.prepare(
    `INSERT INTO audit_logs (id, actor_uid, actor_email, action, resource_type, resource_id, details_json, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
  ).run(newId('aud'), actorUid, actorEmail, action, resourceType, resourceId, JSON.stringify(details), new Date().toISOString());
}

export function createNotification(input: {
  userId?: string | null;
  recipientEmail: string;
  bookingId?: string | null;
  type: string;
  title: string;
  message: string;
  actionUrl?: string | null;
}): { id: string; recipientEmail: string; type: string; title: string; message: string; createdAt: string } {
  const db = getDb();
  const id = newId('ntf');
  const now = new Date().toISOString();
  db.prepare(
    `INSERT INTO notifications (id, user_id, recipient_email, booking_id, type, title, message, action_url, is_read, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`
  ).run(
    id,
    input.userId || null,
    input.recipientEmail.toLowerCase(),
    input.bookingId || null,
    input.type,
    input.title,
    input.message,
    input.actionUrl || null,
    now
  );

  broadcastRealtimeEvent('notification:new', id, {
    recipientEmail: input.recipientEmail.toLowerCase(),
    type: input.type,
    title: input.title,
    message: input.message,
    bookingId: input.bookingId || null,
  });

  return {
    id,
    recipientEmail: input.recipientEmail.toLowerCase(),
    type: input.type,
    title: input.title,
    message: input.message,
    createdAt: now,
  };
}

export function scheduleJob(input: {
  jobType: 'COMMITMENT_REMINDER' | 'COMMITMENT_DEADLINE' | 'WAITLIST_EXPIRE' | 'FOLLOWUP_REMINDER';
  idempotencyKey: string;
  targetId: string;
  runAt: string;
  payload: Record<string, unknown>;
}): void {
  const db = getDb();
  const now = new Date().toISOString();
  db.prepare(
    `INSERT INTO scheduled_jobs (id, job_type, idempotency_key, target_id, run_at, status, attempts, max_attempts, last_error, payload_json, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, 'PENDING', 0, 3, NULL, ?, ?, ?)
     ON CONFLICT(idempotency_key) DO UPDATE SET
       run_at = excluded.run_at,
       status = 'PENDING',
       payload_json = excluded.payload_json,
       updated_at = excluded.updated_at`
  ).run(newId('job'), input.jobType, input.idempotencyKey, input.targetId, input.runAt, JSON.stringify(input.payload), now, now);
}

export function cancelJobsForTarget(targetId: string, jobTypes?: string[]): void {
  const db = getDb();
  const now = new Date().toISOString();
  if (jobTypes && jobTypes.length > 0) {
    const placeholders = jobTypes.map(() => '?').join(',');
    db.prepare(
      `UPDATE scheduled_jobs SET status = 'CANCELLED', updated_at = ? WHERE target_id = ? AND status = 'PENDING' AND job_type IN (${placeholders})`
    ).run(now, targetId, ...jobTypes);
  } else {
    db.prepare(`UPDATE scheduled_jobs SET status = 'CANCELLED', updated_at = ? WHERE target_id = ? AND status = 'PENDING'`).run(
      now,
      targetId
    );
  }
}

export function computeAvailableSlots(eventTypeIdOrSlug: string, dateStr: string): {
  eventType: EventTypeRow;
  date: string;
  slots: Array<{
    startTime: string;
    endTime: string;
    status: 'AVAILABLE' | 'BOOKED' | 'RECOVERY_HOLD';
    bookingId?: string;
    waitlistCount: number;
  }>;
} {
  const db = getDb();
  const eventType = db
    .prepare('SELECT * FROM event_types WHERE id = ? OR slug = ? LIMIT 1')
    .get(eventTypeIdOrSlug, eventTypeIdOrSlug) as unknown as EventTypeRow | undefined;

  if (!eventType) {
    throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Event type not found.');
  }

  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) {
    throw new DomainError(400, 'INVALID_DATE', 'Date must be formatted as YYYY-MM-DD.');
  }

  const dayDate = new Date(`${dateStr}T00:00:00.000Z`);
  if (Number.isNaN(dayDate.getTime())) {
    throw new DomainError(400, 'INVALID_DATE', 'Invalid calendar date.');
  }
  const dayOfWeek = dayDate.getUTCDay();

  const windows = db
    .prepare('SELECT * FROM availability WHERE event_type_id = ? AND day_of_week = ?')
    .all(eventType.id, dayOfWeek) as Array<{ start_time: string; end_time: string }>;

  const effectiveWindows =
    windows.length > 0
      ? windows
      : [{ start_time: '09:00', end_time: '17:00' }];

  const dayStartIso = `${dateStr}T00:00:00.000Z`;
  const dayEndIso = `${dateStr}T23:59:59.999Z`;

  const activeLocks = db
    .prepare(
      `SELECT * FROM slot_locks
       WHERE host_id = ? AND lock_status = 'ACTIVE' AND slot_start >= ? AND slot_start <= ?`
    )
    .all(eventType.owner_id, dayStartIso, dayEndIso) as Array<{
    slot_start: string;
    slot_end: string;
    booking_id: string | null;
  }>;

  const waitlistCounts = db
    .prepare(
      `SELECT slot_start, slot_end, COUNT(*) as cnt
       FROM waitlist_entries
       WHERE event_type_id = ? AND slot_start >= ? AND slot_start <= ? AND status IN ('WAITING', 'INVITED')
       GROUP BY slot_start, slot_end`
    )
    .all(eventType.id, dayStartIso, dayEndIso) as Array<{ slot_start: string; slot_end: string; cnt: number }>;

  const countMap = new Map<string, number>();
  for (const row of waitlistCounts) {
    countMap.set(`${row.slot_start}|${row.slot_end}`, row.cnt);
  }

  const slots: Array<{
    startTime: string;
    endTime: string;
    status: 'AVAILABLE' | 'BOOKED' | 'RECOVERY_HOLD';
    bookingId?: string;
    waitlistCount: number;
  }> = [];

  for (const win of effectiveWindows) {
    const [sh, sm] = win.start_time.split(':').map(Number);
    const [eh, em] = win.end_time.split(':').map(Number);
    let cursorMs = Date.UTC(dayDate.getUTCFullYear(), dayDate.getUTCMonth(), dayDate.getUTCDate(), sh, sm, 0, 0);
    const windowEndMs = Date.UTC(dayDate.getUTCFullYear(), dayDate.getUTCMonth(), dayDate.getUTCDate(), eh, em, 0, 0);
    const stepMs = eventType.duration_minutes * 60_000;

    while (cursorMs + stepMs <= windowEndMs) {
      const startIso = new Date(cursorMs).toISOString();
      const endIso = new Date(cursorMs + stepMs).toISOString();
      const overlap = activeLocks.find((l) => l.slot_start < endIso && l.slot_end > startIso);

      let status: 'AVAILABLE' | 'BOOKED' | 'RECOVERY_HOLD' = 'AVAILABLE';
      if (overlap) {
        status = overlap.booking_id ? 'BOOKED' : 'RECOVERY_HOLD';
      }

      slots.push({
        startTime: startIso,
        endTime: endIso,
        status,
        bookingId: overlap?.booking_id || undefined,
        waitlistCount: countMap.get(`${startIso}|${endIso}`) || 0,
      });

      cursorMs += stepMs;
    }
  }

  return { eventType, date: dateStr, slots };
}

export async function createBooking(input: {
  eventTypeIdOrSlug: string;
  startTime: string;
  attendeeName: string;
  attendeeEmail: string;
  title?: string;
  notes?: string;
  timezone?: string;
  actorUid?: string | null;
  commitmentWindowSeconds?: number;
}): Promise<{
  booking: BookingRow;
  commitment: CommitmentRow;
  hostActionToken: string;
  attendeeActionToken: string;
}> {
  const db = getDb();
  const eventType = db
    .prepare('SELECT * FROM event_types WHERE id = ? OR slug = ? LIMIT 1')
    .get(input.eventTypeIdOrSlug, input.eventTypeIdOrSlug) as unknown as EventTypeRow | undefined;

  if (!eventType || !eventType.is_active) {
    throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Event type not found or inactive.');
  }

  const host = db.prepare('SELECT id, email, name FROM users WHERE id = ?').get(eventType.owner_id) as
    | { id: string; email: string; name: string }
    | undefined;
  if (!host) {
    throw new DomainError(500, 'HOST_MISSING', 'Configured event type host does not exist.');
  }

  const startDate = new Date(input.startTime);
  if (Number.isNaN(startDate.getTime())) {
    throw new DomainError(400, 'INVALID_START_TIME', 'Invalid ISO-8601 startTime.');
  }
  const endDate = new Date(startDate.getTime() + eventType.duration_minutes * 60_000);
  const startIso = startDate.toISOString();
  const endIso = endDate.toISOString();
  const nowDate = new Date();
  const nowIso = nowDate.toISOString();

  // Compute commitment deadline server-side from explicit timeframe window or event type lead hours
  let deadlineMs: number;
  let reminderMs: number;
  if (
    typeof input.commitmentWindowSeconds === 'number' &&
    Number.isFinite(input.commitmentWindowSeconds) &&
    input.commitmentWindowSeconds >= 15 &&
    input.commitmentWindowSeconds <= 3600
  ) {
    deadlineMs = nowDate.getTime() + input.commitmentWindowSeconds * 1000;
    reminderMs = nowDate.getTime() + Math.max(5, Math.floor(input.commitmentWindowSeconds / 2)) * 1000;
  } else {
    const leadMs = eventType.commitment_lead_hours * 3600_000;
    deadlineMs = startDate.getTime() - leadMs;
    if (deadlineMs <= nowDate.getTime()) {
      // If booked within the commitment window, set deadline to midpoint before start (minimum 5 minutes or startTime)
      deadlineMs = Math.max(
        nowDate.getTime() + 5 * 60_000,
        Math.min(startDate.getTime(), nowDate.getTime() + 60 * 60_000)
      );
    }
    reminderMs = Math.max(nowDate.getTime() + 60_000, deadlineMs - eventType.reminder_lead_hours * 3600_000);
  }
  const deadlineIso = new Date(deadlineMs).toISOString();
  const reminderIso = new Date(reminderMs).toISOString();

  const attendeeEmail = input.attendeeEmail.trim().toLowerCase();

  const created = withTransaction(db, () => {
    // Check overlapping active slot locks
    const overlap = db
      .prepare(
        `SELECT id, booking_id, locked_by_email FROM slot_locks
         WHERE host_id = ? AND lock_status = 'ACTIVE' AND slot_start < ? AND slot_end > ? LIMIT 1`
      )
      .get(host.id, endIso, startIso) as { id: string; booking_id: string | null; locked_by_email: string } | undefined;

    if (overlap) {
      throw new DomainError(
        409,
        'SLOT_UNAVAILABLE',
        'This time slot is already booked or held for waitlist recovery. You can join the waitlist instead.'
      );
    }

    // Resolve or create attendee user record
    let attendeeRow = db.prepare('SELECT id FROM users WHERE email = ?').get(attendeeEmail) as { id: string } | undefined;
    if (!attendeeRow) {
      const attId = newId('usr');
      db.prepare(
        `INSERT INTO users (id, firebase_uid, email, name, role, timezone, avatar_url, created_at, updated_at)
         VALUES (?, NULL, ?, ?, 'USER', ?, NULL, ?, ?)`
      ).run(attId, attendeeEmail, input.attendeeName.trim(), input.timezone || 'UTC', nowIso, nowIso);
      attendeeRow = { id: attId };
    }

    const bookingId = newId('bkg');
    const lockId = newId('lck');
    const commitmentId = newId('cmt');

    db.prepare(
      `INSERT INTO bookings (
        id, event_type_id, host_id, attendee_id, attendee_name, attendee_email,
        title, notes, start_time, end_time, timezone, status, commitment_status,
        commitment_deadline, calendar_sync_status, calendar_event_id, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING_COMMITMENT', 'PENDING', ?, 'PENDING', NULL, ?, ?)`
    ).run(
      bookingId,
      eventType.id,
      host.id,
      attendeeRow.id,
      input.attendeeName.trim(),
      attendeeEmail,
      (input.title || eventType.title).trim(),
      (input.notes || '').trim(),
      startIso,
      endIso,
      input.timezone || 'UTC',
      deadlineIso,
      nowIso,
      nowIso
    );

    try {
      db.prepare(
        `INSERT INTO slot_locks (id, host_id, slot_start, slot_end, booking_id, locked_by_email, lock_status, expires_at, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, 'ACTIVE', NULL, ?, ?)`
      ).run(lockId, host.id, startIso, endIso, bookingId, attendeeEmail, nowIso, nowIso);
    } catch {
      throw new DomainError(409, 'SLOT_LOCK_CONFLICT', 'Concurrent booking detected for this slot.');
    }

    db.prepare(
      `INSERT INTO commitments (
        id, booking_id, host_status, attendee_status, overall_state, color_signal,
        deadline_at, reminder_sent_at, non_response_policy, host_responded_at, attendee_responded_at,
        created_at, updated_at
      ) VALUES (?, ?, 'PENDING', 'PENDING', 'PENDING', 'YELLOW', ?, NULL, ?, NULL, NULL, ?, ?)`
    ).run(commitmentId, bookingId, deadlineIso, eventType.non_response_policy, nowIso, nowIso);

    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(bookingId) as unknown as BookingRow;
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitmentId) as unknown as CommitmentRow;
    return { booking, commitment };
  });

  // Schedule persistent commitment reminder & deadline jobs
  scheduleJob({
    jobType: 'COMMITMENT_REMINDER',
    idempotencyKey: `commitment:${created.commitment.id}:reminder`,
    targetId: created.commitment.id,
    runAt: reminderIso,
    payload: { bookingId: created.booking.id, commitmentId: created.commitment.id },
  });
  scheduleJob({
    jobType: 'COMMITMENT_DEADLINE',
    idempotencyKey: `commitment:${created.commitment.id}:deadline`,
    targetId: created.commitment.id,
    runAt: deadlineIso,
    payload: { bookingId: created.booking.id, commitmentId: created.commitment.id },
  });

  const hostActionToken = signActionToken({
    purpose: 'COMMITMENT',
    resourceId: created.commitment.id,
    actorRole: 'HOST',
    actorEmail: host.email,
  });
  const attendeeActionToken = signActionToken({
    purpose: 'COMMITMENT',
    resourceId: created.commitment.id,
    actorRole: 'ATTENDEE',
    actorEmail: attendeeEmail,
  });

  createNotification({
    userId: host.id,
    recipientEmail: host.email,
    bookingId: created.booking.id,
    type: 'COMMITMENT_REQUEST',
    title: 'Commitment confirmation needed (Host)',
    message: `Are you still committed to attending "${created.booking.title}" with ${created.booking.attendee_name}? Confirm before ${deadlineIso}.`,
  });

  createNotification({
    userId: created.booking.attendee_id,
    recipientEmail: attendeeEmail,
    bookingId: created.booking.id,
    type: 'COMMITMENT_REQUEST',
    title: 'Commitment confirmation needed (Attendee)',
    message: `Are you still committed to attending "${created.booking.title}"? Confirm YES or release your slot before ${deadlineIso}.`,
  });

  writeAuditLog(input.actorUid || null, attendeeEmail, 'BOOKING_CREATED', 'booking', created.booking.id, {
    eventTypeId: eventType.id,
    startTime: startIso,
    endTime: endIso,
    commitmentDeadline: deadlineIso,
  });

  await syncCalendarSafely({
    bookingId: created.booking.id,
    action: 'UPSERT',
    title: created.booking.title,
    startTime: startIso,
    endTime: endIso,
    hostEmail: host.email,
    attendeeEmail,
  });

  void dispatchFetchAgent('/agents/booking-event', 'BookingEventAgent', created.booking.id, 'booking.created', {
    event: 'booking.created',
    bookingId: created.booking.id,
    title: created.booking.title,
    startTime: startIso,
  });

  const refreshedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(created.booking.id) as unknown as BookingRow;
  broadcastRealtimeEvent('booking:created', refreshedBooking.id, {
    booking: refreshedBooking,
    commitment: created.commitment,
  });

  return {
    booking: refreshedBooking,
    commitment: created.commitment,
    hostActionToken,
    attendeeActionToken,
  };
}

export async function respondToCommitment(input: {
  commitmentId: string;
  actorRole: 'HOST' | 'ATTENDEE';
  actorEmail: string;
  actorUid?: string | null;
  decision: 'YES' | 'NO';
  reason?: string;
}): Promise<{ commitment: CommitmentRow; booking: BookingRow; recoveryResult?: Record<string, unknown> }> {
  const db = getDb();
  const nowIso = new Date().toISOString();

  const result = withTransaction(db, () => {
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(input.commitmentId) as
      | CommitmentRow
      | undefined;
    if (!commitment) {
      throw new DomainError(404, 'COMMITMENT_NOT_FOUND', 'Commitment request not found.');
    }

    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(commitment.booking_id) as unknown as BookingRow | undefined;
    if (!booking) {
      throw new DomainError(404, 'BOOKING_NOT_FOUND', 'Associated booking not found.');
    }

    if (commitment.overall_state !== 'PENDING') {
      throw new DomainError(
        409,
        'COMMITMENT_ALREADY_FINALIZED',
        `Commitment is already finalized with state ${commitment.overall_state}.`
      );
    }

    const currentPartyStatus = input.actorRole === 'HOST' ? commitment.host_status : commitment.attendee_status;
    if (currentPartyStatus !== 'PENDING') {
      throw new DomainError(
        409,
        'DUPLICATE_COMMITMENT_RESPONSE',
        `${input.actorRole} has already submitted a commitment response (${currentPartyStatus}).`
      );
    }

    db.prepare(
      `INSERT INTO commitment_responses (id, commitment_id, booking_id, actor_role, actor_email, decision, reason, responded_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
    ).run(
      newId('cmr'),
      commitment.id,
      booking.id,
      input.actorRole,
      input.actorEmail.toLowerCase(),
      input.decision,
      input.reason || null,
      nowIso
    );

    if (input.decision === 'NO') {
      if (input.actorRole === 'HOST') {
        db.prepare(
          `UPDATE commitments SET host_status = 'DECLINED', host_responded_at = ?, overall_state = 'DECLINED', color_signal = 'RED', updated_at = ? WHERE id = ?`
        ).run(nowIso, nowIso, commitment.id);
      } else {
        db.prepare(
          `UPDATE commitments SET attendee_status = 'DECLINED', attendee_responded_at = ?, overall_state = 'DECLINED', color_signal = 'RED', updated_at = ? WHERE id = ?`
        ).run(nowIso, nowIso, commitment.id);
      }
      return { action: 'TRIGGER_CANCEL' as const, commitmentId: commitment.id, bookingId: booking.id };
    }

    // YES branch
    if (input.actorRole === 'HOST') {
      db.prepare(`UPDATE commitments SET host_status = 'COMMITTED', host_responded_at = ?, updated_at = ? WHERE id = ?`).run(
        nowIso,
        nowIso,
        commitment.id
      );
    } else {
      db.prepare(
        `UPDATE commitments SET attendee_status = 'COMMITTED', attendee_responded_at = ?, updated_at = ? WHERE id = ?`
      ).run(nowIso, nowIso, commitment.id);
    }

    const updatedCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitment.id) as unknown as CommitmentRow;
    const bothCommitted =
      updatedCommitment.host_status === 'COMMITTED' && updatedCommitment.attendee_status === 'COMMITTED';

    if (bothCommitted) {
      db.prepare(
        `UPDATE commitments SET overall_state = 'COMMITTED', color_signal = 'GREEN', updated_at = ? WHERE id = ?`
      ).run(nowIso, commitment.id);
      db.prepare(
        `UPDATE bookings SET status = 'COMMITTED', commitment_status = 'COMMITTED', updated_at = ? WHERE id = ?`
      ).run(nowIso, booking.id);
      return { action: 'BOTH_COMMITTED' as const, commitmentId: commitment.id, bookingId: booking.id };
    }

    return { action: 'PARTIAL_COMMITTED' as const, commitmentId: commitment.id, bookingId: booking.id };
  });

  writeAuditLog(input.actorUid || null, input.actorEmail, `COMMITMENT_${input.decision}`, 'commitment', input.commitmentId, {
    actorRole: input.actorRole,
    reason: input.reason || null,
  });

  if (result.action === 'TRIGGER_CANCEL') {
    cancelJobsForTarget(input.commitmentId);
    const recovery = await cancelBookingAndRecoverSlot({
      bookingId: result.bookingId,
      actorRole: input.actorRole,
      actorEmail: input.actorEmail,
      actorUid: input.actorUid,
      triggerSource: 'COMMITMENT_DECLINED',
      reason: input.reason || `${input.actorRole} declined commitment and released the slot.`,
    });
    const finalCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(input.commitmentId) as unknown as CommitmentRow;
    const finalBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(result.bookingId) as unknown as BookingRow;
    broadcastRealtimeEvent('commitment:updated', finalCommitment.id, {
      commitment: finalCommitment,
      booking: finalBooking,
    });
    return { commitment: finalCommitment, booking: finalBooking, recoveryResult: recovery };
  }

  if (result.action === 'BOTH_COMMITTED') {
    cancelJobsForTarget(input.commitmentId);
    const finalCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(input.commitmentId) as unknown as CommitmentRow;
    const finalBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(result.bookingId) as unknown as BookingRow;
    const host = db.prepare('SELECT email FROM users WHERE id = ?').get(finalBooking.host_id) as { email: string };
    createNotification({
      userId: finalBooking.host_id,
      recipientEmail: host.email,
      bookingId: finalBooking.id,
      type: 'COMMITMENT_CONFIRMED',
      title: 'Meeting Fully Committed (Green)',
      message: `Both host and ${finalBooking.attendee_name} confirmed attendance for "${finalBooking.title}".`,
    });
    createNotification({
      userId: finalBooking.attendee_id,
      recipientEmail: finalBooking.attendee_email,
      bookingId: finalBooking.id,
      type: 'COMMITMENT_CONFIRMED',
      title: 'Meeting Fully Committed (Green)',
      message: `Both parties confirmed commitment for "${finalBooking.title}".`,
    });
    void dispatchFetchAgent('/agents/commitment-monitor', 'CommitmentMonitorAgent', finalBooking.id, 'commitment.green', {
      overallState: 'COMMITTED',
      hostStatus: 'COMMITTED',
      attendeeStatus: 'COMMITTED',
      deadlineAt: finalCommitment.deadline_at,
    });
    broadcastRealtimeEvent('commitment:updated', finalCommitment.id, {
      commitment: finalCommitment,
      booking: finalBooking,
    });
    return { commitment: finalCommitment, booking: finalBooking };
  }

  const finalCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(input.commitmentId) as unknown as CommitmentRow;
  const finalBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(result.bookingId) as unknown as BookingRow;
  void dispatchFetchAgent('/agents/commitment-monitor', 'CommitmentMonitorAgent', finalBooking.id, 'commitment.partial', {
    overallState: finalCommitment.overall_state,
    hostStatus: finalCommitment.host_status,
    attendeeStatus: finalCommitment.attendee_status,
    deadlineAt: finalCommitment.deadline_at,
  });
  broadcastRealtimeEvent('commitment:updated', finalCommitment.id, {
    commitment: finalCommitment,
    booking: finalBooking,
  });
  return { commitment: finalCommitment, booking: finalBooking };
}

export async function processCommitmentExpiration(commitmentId: string): Promise<{
  processed: boolean;
  policyApplied?: string;
}> {
  const db = getDb();
  const nowIso = new Date().toISOString();

  const outcome = withTransaction(db, () => {
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitmentId) as unknown as CommitmentRow | undefined;
    if (!commitment || commitment.overall_state !== 'PENDING') {
      return { processed: false as const };
    }

    const newHostStatus = commitment.host_status === 'PENDING' ? 'EXPIRED' : commitment.host_status;
    const newAttendeeStatus = commitment.attendee_status === 'PENDING' ? 'EXPIRED' : commitment.attendee_status;

    db.prepare(
      `UPDATE commitments
       SET host_status = ?, attendee_status = ?, overall_state = 'EXPIRED', color_signal = 'RED', updated_at = ?
       WHERE id = ?`
    ).run(newHostStatus, newAttendeeStatus, nowIso, commitment.id);

    return {
      processed: true as const,
      bookingId: commitment.booking_id,
      policy: commitment.non_response_policy,
    };
  });

  if (!outcome.processed) {
    return { processed: false };
  }

  writeAuditLog(null, 'system@kal.com', 'COMMITMENT_EXPIRED', 'commitment', commitmentId, {
    bookingId: outcome.bookingId,
    policy: outcome.policy,
  });

  if (outcome.policy === 'AUTO_CANCEL_AND_RECOVER') {
    await cancelBookingAndRecoverSlot({
      bookingId: outcome.bookingId,
      actorRole: 'SYSTEM',
      actorEmail: 'system@kal.com',
      triggerSource: 'COMMITMENT_EXPIRED',
      reason: 'Commitment deadline expired without two-sided confirmation. Initiating slot recovery.',
      skipWaitlistRecovery: false,
    });
  } else if (outcome.policy === 'AUTO_CANCEL_NO_RECOVER') {
    await cancelBookingAndRecoverSlot({
      bookingId: outcome.bookingId,
      actorRole: 'SYSTEM',
      actorEmail: 'system@kal.com',
      triggerSource: 'COMMITMENT_EXPIRED',
      reason: 'Commitment deadline expired without two-sided confirmation. Slot released.',
      skipWaitlistRecovery: true,
    });
  } else {
    // NOTIFY_HOST_ONLY — do NOT cancel without explicit policy!
    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(outcome.bookingId) as unknown as BookingRow;
    db.prepare(`UPDATE bookings SET commitment_status = 'EXPIRED', updated_at = ? WHERE id = ?`).run(nowIso, booking.id);
    const host = db.prepare('SELECT email FROM users WHERE id = ?').get(booking.host_id) as { email: string };
    createNotification({
      userId: booking.host_id,
      recipientEmail: host.email,
      bookingId: booking.id,
      type: 'COMMITMENT_EXPIRED_ALERT',
      title: 'Commitment deadline expired (Hold retained)',
      message: `Commitment deadline passed for "${booking.title}". Policy is set to NOTIFY_HOST_ONLY, so the meeting was not auto-cancelled.`,
    });
  }

  const updatedCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitmentId) as unknown as CommitmentRow;
  const updatedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(outcome.bookingId) as unknown as BookingRow;
  broadcastRealtimeEvent('commitment:updated', commitmentId, {
    commitment: updatedCommitment,
    booking: updatedBooking,
  });

  return { processed: true, policyApplied: outcome.policy };
}

export function advanceWaitlistQueueInTx(
  eventTypeId: string,
  hostId: string,
  slotStart: string,
  slotEnd: string
): {
  invitedEntry: Record<string, unknown> | null;
  slotReleased: boolean;
  waitlistToken?: string;
} {
  const db = getDb();
  const nowDate = new Date();
  const nowIso = nowDate.toISOString();

  const eventType = db.prepare('SELECT * FROM event_types WHERE id = ?').get(eventTypeId) as unknown as EventTypeRow;
  const orderSql =
    eventType.waitlist_priority_mode === 'PRIORITY_FIRST'
      ? 'ORDER BY priority_score DESC, position ASC, created_at ASC'
      : 'ORDER BY position ASC, created_at ASC';

  const nextEntry = db
    .prepare(
      `SELECT * FROM waitlist_entries
       WHERE event_type_id = ? AND slot_start = ? AND slot_end = ? AND status = 'WAITING'
       ${orderSql} LIMIT 1`
    )
    .get(eventTypeId, slotStart, slotEnd) as
    | {
        id: string;
        event_type_id: string;
        slot_start: string;
        slot_end: string;
        user_id: string | null;
        email: string;
        name: string;
        position: number;
        priority_tier: string;
      }
    | undefined;

  if (!nextEntry) {
    // Queue is empty: release slot lock atomically so it becomes available again
    db.prepare(
      `UPDATE slot_locks SET lock_status = 'RELEASED', booking_id = NULL, updated_at = ?
       WHERE host_id = ? AND slot_start = ? AND slot_end = ? AND lock_status = 'ACTIVE'`
    ).run(nowIso, hostId, slotStart, slotEnd);
    return { invitedEntry: null, slotReleased: true };
  }

  const expiresIso = new Date(nowDate.getTime() + eventType.waitlist_accept_minutes * 60_000).toISOString();

  db.prepare(
    `UPDATE waitlist_entries
     SET status = 'INVITED', invited_at = ?, invitation_expires_at = ?, updated_at = ?
     WHERE id = ? AND status = 'WAITING'`
  ).run(nowIso, expiresIso, nowIso, nextEntry.id);

  // Hold the slot lock strictly for the invited waitlist candidate
  const existingLock = db
    .prepare(
      `SELECT id FROM slot_locks WHERE host_id = ? AND slot_start = ? AND slot_end = ? AND lock_status = 'ACTIVE' LIMIT 1`
    )
    .get(hostId, slotStart, slotEnd) as { id: string } | undefined;

  if (existingLock) {
    db.prepare(
      `UPDATE slot_locks SET booking_id = NULL, locked_by_email = ?, expires_at = ?, updated_at = ? WHERE id = ?`
    ).run(nextEntry.email, expiresIso, nowIso, existingLock.id);
  } else {
    db.prepare(
      `INSERT INTO slot_locks (id, host_id, slot_start, slot_end, booking_id, locked_by_email, lock_status, expires_at, created_at, updated_at)
       VALUES (?, ?, ?, ?, NULL, ?, 'ACTIVE', ?, ?, ?)`
    ).run(newId('lck'), hostId, slotStart, slotEnd, nextEntry.email, expiresIso, nowIso, nowIso);
  }

  const updated = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(nextEntry.id) as Record<string, unknown>;
  const waitlistToken = signActionToken({
    purpose: 'WAITLIST',
    resourceId: nextEntry.id,
    actorRole: 'WAITLIST',
    actorEmail: nextEntry.email,
  });

  return { invitedEntry: updated, slotReleased: false, waitlistToken };
}

export async function cancelBookingAndRecoverSlot(input: {
  bookingId: string;
  actorRole: 'HOST' | 'ATTENDEE' | 'SYSTEM';
  actorEmail: string;
  actorUid?: string | null;
  triggerSource: 'MANUAL_CANCEL' | 'COMMITMENT_DECLINED' | 'COMMITMENT_EXPIRED';
  reason: string;
  skipWaitlistRecovery?: boolean;
}): Promise<{
  booking: BookingRow;
  slotReleased: boolean;
  recoveryInitiated: boolean;
  invitedWaitlistEntry: Record<string, unknown> | null;
  waitlistActionToken?: string;
}> {
  const db = getDb();
  const nowIso = new Date().toISOString();

  const txResult = withTransaction(db, () => {
    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(input.bookingId) as unknown as BookingRow | undefined;
    if (!booking) {
      throw new DomainError(404, 'BOOKING_NOT_FOUND', 'Booking not found.');
    }
    if (booking.status === 'CANCELLED' || booking.status === 'COMPLETED') {
      throw new DomainError(409, 'BOOKING_ALREADY_CLOSED', `Booking is already ${booking.status}.`);
    }

    const nextCommitmentStatus =
      input.triggerSource === 'COMMITMENT_DECLINED'
        ? 'DECLINED'
        : input.triggerSource === 'COMMITMENT_EXPIRED'
          ? 'EXPIRED'
          : 'CANCELLED';

    db.prepare(`UPDATE bookings SET status = 'CANCELLED', commitment_status = ?, updated_at = ? WHERE id = ?`).run(
      nextCommitmentStatus,
      nowIso,
      booking.id
    );

    const commitment = db.prepare('SELECT * FROM commitments WHERE booking_id = ?').get(booking.id) as
      | CommitmentRow
      | undefined;
    if (commitment && commitment.overall_state === 'PENDING') {
      db.prepare(
        `UPDATE commitments SET overall_state = 'CANCELLED', color_signal = 'RED', updated_at = ? WHERE id = ?`
      ).run(nowIso, commitment.id);
    }

    let recovery: {
      invitedEntry: Record<string, unknown> | null;
      slotReleased: boolean;
      waitlistToken?: string;
    };

    if (input.skipWaitlistRecovery) {
      db.prepare(
        `UPDATE slot_locks SET lock_status = 'RELEASED', booking_id = NULL, updated_at = ?
         WHERE host_id = ? AND slot_start = ? AND slot_end = ? AND lock_status = 'ACTIVE'`
      ).run(nowIso, booking.host_id, booking.start_time, booking.end_time);
      recovery = { invitedEntry: null, slotReleased: true };
    } else {
      recovery = advanceWaitlistQueueInTx(booking.event_type_id, booking.host_id, booking.start_time, booking.end_time);
    }

    db.prepare(
      `INSERT INTO cancellation_logs (id, booking_id, actor_role, actor_email, trigger_source, reason, slot_released, recovery_initiated, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
    ).run(
      newId('cxl'),
      booking.id,
      input.actorRole,
      input.actorEmail.toLowerCase(),
      input.triggerSource,
      input.reason,
      recovery.slotReleased ? 1 : 0,
      recovery.invitedEntry ? 1 : 0,
      nowIso
    );

    const updatedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(booking.id) as unknown as BookingRow;
    return {
      booking: updatedBooking,
      commitmentId: commitment?.id,
      ...recovery,
    };
  });

  if (txResult.commitmentId) {
    cancelJobsForTarget(txResult.commitmentId);
  }

  const host = db.prepare('SELECT email FROM users WHERE id = ?').get(txResult.booking.host_id) as { email: string };
  await syncCalendarSafely({
    bookingId: txResult.booking.id,
    action: 'CANCEL',
    title: txResult.booking.title,
    startTime: txResult.booking.start_time,
    endTime: txResult.booking.end_time,
    hostEmail: host.email,
    attendeeEmail: txResult.booking.attendee_email,
  });

  createNotification({
    userId: txResult.booking.host_id,
    recipientEmail: host.email,
    bookingId: txResult.booking.id,
    type: 'BOOKING_CANCELLED',
    title: 'Booking Cancelled',
    message: `"${txResult.booking.title}" was cancelled (${input.triggerSource}). ${txResult.invitedEntry ? 'Next waitlisted attendee has been invited.' : 'Slot released to availability.'}`,
  });

  createNotification({
    userId: txResult.booking.attendee_id,
    recipientEmail: txResult.booking.attendee_email,
    bookingId: txResult.booking.id,
    type: 'BOOKING_CANCELLED',
    title: 'Booking Cancelled',
    message: `Your booking "${txResult.booking.title}" has been cancelled (${input.reason}).`,
  });

  if (txResult.invitedEntry) {
    const entry = txResult.invitedEntry as { id: string; email: string; name: string; invitation_expires_at: string };
    scheduleJob({
      jobType: 'WAITLIST_EXPIRE',
      idempotencyKey: `waitlist:${entry.id}:expire`,
      targetId: entry.id,
      runAt: entry.invitation_expires_at,
      payload: { waitlistEntryId: entry.id },
    });

    createNotification({
      recipientEmail: entry.email,
      bookingId: txResult.booking.id,
      type: 'WAITLIST_INVITED',
      title: 'Slot Available — Accept Invitation',
      message: `A slot opened for "${txResult.booking.title}" (${txResult.booking.start_time}). Accept before ${entry.invitation_expires_at}.`,
    });

    broadcastRealtimeEvent('waitlist:invited', entry.id, { entry: txResult.invitedEntry });
  }

  writeAuditLog(input.actorUid || null, input.actorEmail, 'BOOKING_CANCELLED', 'booking', txResult.booking.id, {
    triggerSource: input.triggerSource,
    reason: input.reason,
    recoveryInitiated: Boolean(txResult.invitedEntry),
  });

  void dispatchFetchAgent('/agents/booking-event', 'BookingEventAgent', txResult.booking.id, 'booking.cancelled', {
    event: 'booking.cancelled',
    bookingId: txResult.booking.id,
    title: txResult.booking.title,
    recoveryInitiated: Boolean(txResult.invitedEntry),
  });

  const refreshed = db.prepare('SELECT * FROM bookings WHERE id = ?').get(txResult.booking.id) as unknown as BookingRow;
  broadcastRealtimeEvent('booking:cancelled', refreshed.id, {
    booking: refreshed,
    invitedWaitlistEntry: txResult.invitedEntry,
  });

  return {
    booking: refreshed,
    slotReleased: txResult.slotReleased,
    recoveryInitiated: Boolean(txResult.invitedEntry),
    invitedWaitlistEntry: txResult.invitedEntry,
    waitlistActionToken: txResult.waitlistToken,
  };
}

export function joinWaitlist(input: {
  eventTypeIdOrSlug: string;
  slotStart: string;
  slotEnd: string;
  name: string;
  email: string;
  priorityTier?: 'STANDARD' | 'VIP' | 'URGENT';
  userId?: string | null;
}): Record<string, unknown> {
  const db = getDb();
  const nowIso = new Date().toISOString();
  const email = input.email.trim().toLowerCase();

  const eventType = db
    .prepare('SELECT * FROM event_types WHERE id = ? OR slug = ? LIMIT 1')
    .get(input.eventTypeIdOrSlug, input.eventTypeIdOrSlug) as unknown as EventTypeRow | undefined;
  if (!eventType) {
    throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Event type not found.');
  }

  const tier = input.priorityTier || 'STANDARD';
  const priorityScore = tier === 'URGENT' ? 100 : tier === 'VIP' ? 50 : 0;

  const entry = withTransaction(db, () => {
    const existing = db
      .prepare(
        `SELECT id FROM waitlist_entries
         WHERE event_type_id = ? AND slot_start = ? AND slot_end = ? AND email = ? AND status IN ('WAITING', 'INVITED')`
      )
      .get(eventType.id, input.slotStart, input.slotEnd, email);
    if (existing) {
      throw new DomainError(409, 'ALREADY_WAITLISTED', 'You are already on the waitlist for this slot.');
    }

    const maxPos = db
      .prepare(
        `SELECT COALESCE(MAX(position), 0) as max_pos FROM waitlist_entries
         WHERE event_type_id = ? AND slot_start = ? AND slot_end = ?`
      )
      .get(eventType.id, input.slotStart, input.slotEnd) as { max_pos: number };

    const id = newId('wl');
    db.prepare(
      `INSERT INTO waitlist_entries (
        id, event_type_id, slot_start, slot_end, user_id, email, name,
        priority_score, priority_tier, position, status, invited_at, invitation_expires_at, responded_at, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'WAITING', NULL, NULL, NULL, ?, ?)`
    ).run(
      id,
      eventType.id,
      input.slotStart,
      input.slotEnd,
      input.userId || null,
      email,
      input.name.trim(),
      priorityScore,
      tier,
      maxPos.max_pos + 1,
      nowIso,
      nowIso
    );

    return db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(id) as Record<string, unknown>;
  });

  writeAuditLog(input.userId || null, email, 'WAITLIST_JOINED', 'waitlist', String(entry.id), {
    eventTypeId: eventType.id,
    slotStart: input.slotStart,
    priorityTier: tier,
  });

  broadcastRealtimeEvent('waitlist:joined', String(entry.id), { entry });
  return entry;
}

export async function acceptWaitlistInvitation(input: {
  waitlistEntryId: string;
  actorEmail: string;
  actorUid?: string | null;
}): Promise<{
  waitlistEntry: Record<string, unknown>;
  booking: BookingRow;
  commitment: CommitmentRow;
  hostActionToken: string;
  attendeeActionToken: string;
}> {
  const db = getDb();
  const nowDate = new Date();
  const nowIso = nowDate.toISOString();

  const tx = withTransaction(db, () => {
    const entry = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(input.waitlistEntryId) as
      | {
          id: string;
          event_type_id: string;
          slot_start: string;
          slot_end: string;
          user_id: string | null;
          email: string;
          name: string;
          status: string;
          invitation_expires_at: string | null;
        }
      | undefined;

    if (!entry) {
      throw new DomainError(404, 'WAITLIST_ENTRY_NOT_FOUND', 'Waitlist entry not found.');
    }
    if (entry.email.toLowerCase() !== input.actorEmail.toLowerCase()) {
      throw new DomainError(403, 'WAITLIST_FORBIDDEN', 'Only the invited attendee can accept this slot.');
    }
    if (entry.status !== 'INVITED') {
      throw new DomainError(409, 'WAITLIST_NOT_INVITED', `Waitlist entry is ${entry.status}, cannot accept.`);
    }
    if (entry.invitation_expires_at && new Date(entry.invitation_expires_at).getTime() < nowDate.getTime()) {
      throw new DomainError(409, 'WAITLIST_INVITATION_EXPIRED', 'This waitlist invitation has expired.');
    }

    const eventType = db.prepare('SELECT * FROM event_types WHERE id = ?').get(entry.event_type_id) as unknown as EventTypeRow;
    const host = db.prepare('SELECT id, email, name FROM users WHERE id = ?').get(eventType.owner_id) as {
      id: string;
      email: string;
      name: string;
    };

    // Atomic slot lock ownership verification (prevents simultaneous acceptance race)
    const lock = db
      .prepare(
        `SELECT * FROM slot_locks
         WHERE host_id = ? AND slot_start = ? AND slot_end = ? AND lock_status = 'ACTIVE' LIMIT 1`
      )
      .get(host.id, entry.slot_start, entry.slot_end) as
      | { id: string; booking_id: string | null; locked_by_email: string }
      | undefined;

    if (!lock || lock.booking_id !== null || lock.locked_by_email.toLowerCase() !== entry.email.toLowerCase()) {
      throw new DomainError(409, 'SLOT_ALREADY_CLAIMED', 'This slot has already been claimed or lock expired.');
    }

    // Ensure attendee user record exists
    let attUser = db.prepare('SELECT id FROM users WHERE email = ?').get(entry.email.toLowerCase()) as
      | { id: string }
      | undefined;
    if (!attUser) {
      const uid = newId('usr');
      db.prepare(
        `INSERT INTO users (id, firebase_uid, email, name, role, timezone, avatar_url, created_at, updated_at)
         VALUES (?, NULL, ?, ?, 'USER', 'UTC', NULL, ?, ?)`
      ).run(uid, entry.email.toLowerCase(), entry.name, nowIso, nowIso);
      attUser = { id: uid };
    }

    const startMs = new Date(entry.slot_start).getTime();
    let deadlineMs = startMs - eventType.commitment_lead_hours * 3600_000;
    if (deadlineMs <= nowDate.getTime()) {
      deadlineMs = Math.max(nowDate.getTime() + 5 * 60_000, Math.min(startMs, nowDate.getTime() + 60 * 60_000));
    }
    const deadlineIso = new Date(deadlineMs).toISOString();
    const reminderIso = new Date(
      Math.max(nowDate.getTime() + 60_000, deadlineMs - eventType.reminder_lead_hours * 3600_000)
    ).toISOString();

    const bookingId = newId('bkg');
    const commitmentId = newId('cmt');

    db.prepare(
      `INSERT INTO bookings (
        id, event_type_id, host_id, attendee_id, attendee_name, attendee_email,
        title, notes, start_time, end_time, timezone, status, commitment_status,
        commitment_deadline, calendar_sync_status, calendar_event_id, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, 'Recovered from waitlist', ?, ?, 'UTC', 'PENDING_COMMITMENT', 'PENDING', ?, 'PENDING', NULL, ?, ?)`
    ).run(
      bookingId,
      eventType.id,
      host.id,
      attUser.id,
      entry.name,
      entry.email.toLowerCase(),
      eventType.title,
      entry.slot_start,
      entry.slot_end,
      deadlineIso,
      nowIso,
      nowIso
    );

    // Atomically transition slot lock to the new booking
    const lockUpdate = db
      .prepare(
        `UPDATE slot_locks SET booking_id = ?, expires_at = NULL, updated_at = ?
         WHERE id = ? AND booking_id IS NULL AND lock_status = 'ACTIVE'`
      )
      .run(bookingId, nowIso, lock.id);
    if (lockUpdate.changes !== 1) {
      throw new DomainError(409, 'SLOT_ALREADY_CLAIMED', 'Concurrent slot claim detected.');
    }

    db.prepare(
      `UPDATE waitlist_entries SET status = 'ACCEPTED', responded_at = ?, updated_at = ? WHERE id = ? AND status = 'INVITED'`
    ).run(nowIso, nowIso, entry.id);

    db.prepare(
      `INSERT INTO commitments (
        id, booking_id, host_status, attendee_status, overall_state, color_signal,
        deadline_at, reminder_sent_at, non_response_policy, host_responded_at, attendee_responded_at,
        created_at, updated_at
      ) VALUES (?, ?, 'PENDING', 'PENDING', 'PENDING', 'YELLOW', ?, NULL, ?, NULL, NULL, ?, ?)`
    ).run(commitmentId, bookingId, deadlineIso, eventType.non_response_policy, nowIso, nowIso);

    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(bookingId) as unknown as BookingRow;
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitmentId) as unknown as CommitmentRow;
    const updatedEntry = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(entry.id) as Record<
      string,
      unknown
    >;

    return {
      waitlistEntry: updatedEntry,
      booking,
      commitment,
      hostEmail: host.email,
      reminderIso,
      deadlineIso,
    };
  });

  cancelJobsForTarget(input.waitlistEntryId, ['WAITLIST_EXPIRE']);
  scheduleJob({
    jobType: 'COMMITMENT_REMINDER',
    idempotencyKey: `commitment:${tx.commitment.id}:reminder`,
    targetId: tx.commitment.id,
    runAt: tx.reminderIso,
    payload: { bookingId: tx.booking.id, commitmentId: tx.commitment.id },
  });
  scheduleJob({
    jobType: 'COMMITMENT_DEADLINE',
    idempotencyKey: `commitment:${tx.commitment.id}:deadline`,
    targetId: tx.commitment.id,
    runAt: tx.deadlineIso,
    payload: { bookingId: tx.booking.id, commitmentId: tx.commitment.id },
  });

  await syncCalendarSafely({
    bookingId: tx.booking.id,
    action: 'UPSERT',
    title: tx.booking.title,
    startTime: tx.booking.start_time,
    endTime: tx.booking.end_time,
    hostEmail: tx.hostEmail,
    attendeeEmail: tx.booking.attendee_email,
  });

  createNotification({
    userId: tx.booking.host_id,
    recipientEmail: tx.hostEmail,
    bookingId: tx.booking.id,
    type: 'WAITLIST_SLOT_RECOVERED',
    title: 'Waitlist Slot Recovered',
    message: `${tx.booking.attendee_name} accepted the recovered slot for "${tx.booking.title}".`,
  });

  createNotification({
    userId: tx.booking.attendee_id,
    recipientEmail: tx.booking.attendee_email,
    bookingId: tx.booking.id,
    type: 'WAITLIST_BOOKING_CONFIRMED',
    title: 'Slot Confirmed from Waitlist',
    message: `You are booked for "${tx.booking.title}" (${tx.booking.start_time}). Please confirm your commitment.`,
  });

  writeAuditLog(input.actorUid || null, input.actorEmail, 'WAITLIST_ACCEPTED', 'waitlist', input.waitlistEntryId, {
    newBookingId: tx.booking.id,
  });

  const refreshedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(tx.booking.id) as unknown as BookingRow;
  broadcastRealtimeEvent('waitlist:accepted', input.waitlistEntryId, {
    waitlistEntry: tx.waitlistEntry,
    booking: refreshedBooking,
    commitment: tx.commitment,
  });

  return {
    waitlistEntry: tx.waitlistEntry,
    booking: refreshedBooking,
    commitment: tx.commitment,
    hostActionToken: signActionToken({
      purpose: 'COMMITMENT',
      resourceId: tx.commitment.id,
      actorRole: 'HOST',
      actorEmail: tx.hostEmail,
    }),
    attendeeActionToken: signActionToken({
      purpose: 'COMMITMENT',
      resourceId: tx.commitment.id,
      actorRole: 'ATTENDEE',
      actorEmail: tx.booking.attendee_email,
    }),
  };
}

export function declineOrExpireWaitlistInvitation(input: {
  waitlistEntryId: string;
  mode: 'DECLINED' | 'EXPIRED';
  actorEmail: string;
  actorUid?: string | null;
}): {
  updatedEntry: Record<string, unknown>;
  nextInvitedEntry: Record<string, unknown> | null;
  slotReleased: boolean;
  nextWaitlistToken?: string;
} {
  const db = getDb();
  const nowIso = new Date().toISOString();

  const tx = withTransaction(db, () => {
    const entry = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(input.waitlistEntryId) as
      | {
          id: string;
          event_type_id: string;
          slot_start: string;
          slot_end: string;
          email: string;
          status: string;
        }
      | undefined;
    if (!entry) {
      throw new DomainError(404, 'WAITLIST_ENTRY_NOT_FOUND', 'Waitlist entry not found.');
    }
    if (entry.status !== 'INVITED') {
      throw new DomainError(409, 'WAITLIST_NOT_INVITED', `Waitlist entry is ${entry.status}.`);
    }
    if (input.mode === 'DECLINED' && entry.email.toLowerCase() !== input.actorEmail.toLowerCase()) {
      throw new DomainError(403, 'WAITLIST_FORBIDDEN', 'Only the invited attendee can decline this invitation.');
    }

    db.prepare(
      `UPDATE waitlist_entries SET status = ?, responded_at = ?, updated_at = ? WHERE id = ?`
    ).run(input.mode, nowIso, nowIso, entry.id);

    const eventType = db.prepare('SELECT owner_id FROM event_types WHERE id = ?').get(entry.event_type_id) as {
      owner_id: string;
    };

    const next = advanceWaitlistQueueInTx(entry.event_type_id, eventType.owner_id, entry.slot_start, entry.slot_end);
    const updatedEntry = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(entry.id) as Record<
      string,
      unknown
    >;

    return {
      updatedEntry,
      nextInvitedEntry: next.invitedEntry,
      slotReleased: next.slotReleased,
      nextWaitlistToken: next.waitlistToken,
    };
  });

  cancelJobsForTarget(input.waitlistEntryId, ['WAITLIST_EXPIRE']);

  if (tx.nextInvitedEntry) {
    const next = tx.nextInvitedEntry as { id: string; email: string; invitation_expires_at: string };
    scheduleJob({
      jobType: 'WAITLIST_EXPIRE',
      idempotencyKey: `waitlist:${next.id}:expire`,
      targetId: next.id,
      runAt: next.invitation_expires_at,
      payload: { waitlistEntryId: next.id },
    });
    createNotification({
      recipientEmail: next.email,
      type: 'WAITLIST_INVITED',
      title: 'Slot Available — Accept Invitation',
      message: `You are next in line! Accept your open slot before ${next.invitation_expires_at}.`,
    });
    broadcastRealtimeEvent('waitlist:invited', next.id, { entry: tx.nextInvitedEntry });
  }

  writeAuditLog(
    input.actorUid || null,
    input.actorEmail,
    `WAITLIST_${input.mode}`,
    'waitlist',
    input.waitlistEntryId,
    { nextInvitedId: tx.nextInvitedEntry ? (tx.nextInvitedEntry as { id: string }).id : null }
  );

  broadcastRealtimeEvent(
    input.mode === 'DECLINED' ? 'waitlist:declined' : 'waitlist:expired',
    input.waitlistEntryId,
    { entry: tx.updatedEntry, nextInvitedEntry: tx.nextInvitedEntry }
  );

  return tx;
}

export function createEventType(input: {
  ownerId: string;
  actorUid: string | null;
  actorEmail: string;
  slug: string;
  title: string;
  description: string;
  durationMinutes: number;
  teamName: string;
  memberCount?: number;
  commitmentLeadHours?: number;
  reminderLeadHours?: number;
  nonResponsePolicy?: 'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY';
  waitlistAcceptMinutes?: number;
  waitlistPriorityMode?: 'FIFO' | 'PRIORITY_FIRST';
}): EventTypeRow {
  const db = getDb();
  const cleanSlug = input.slug.trim().toLowerCase().replace(/[^a-z0-9-]+/g, '-').replace(/^-|-$/g, '');
  if (!cleanSlug || cleanSlug.length < 2) {
    throw new DomainError(400, 'INVALID_SLUG', 'Event type slug must be at least 2 alphanumeric characters.');
  }

  const nowIso = new Date().toISOString();
  const id = newId('et');

  const created = withTransaction(db, () => {
    const existing = db.prepare('SELECT id FROM event_types WHERE slug = ? LIMIT 1').get(cleanSlug);
    if (existing) {
      throw new DomainError(409, 'SLUG_EXISTS', `An event type with slug "${cleanSlug}" already exists.`);
    }

    db.prepare(
      `INSERT INTO event_types (
        id, owner_id, slug, title, description, duration_minutes, team_name, team_url,
        member_count, commitment_lead_hours, reminder_lead_hours, non_response_policy,
        waitlist_accept_minutes, waitlist_priority_mode, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)`
    ).run(
      id,
      input.ownerId,
      cleanSlug,
      input.title.trim(),
      input.description.trim(),
      input.durationMinutes,
      input.teamName.trim(),
      `team.kal.com/${cleanSlug}`,
      input.memberCount ?? 1,
      input.commitmentLeadHours ?? 24,
      input.reminderLeadHours ?? 4,
      input.nonResponsePolicy ?? 'AUTO_CANCEL_AND_RECOVER',
      input.waitlistAcceptMinutes ?? 30,
      input.waitlistPriorityMode ?? 'FIFO',
      nowIso,
      nowIso
    );

    const insertAvail = db.prepare(
      `INSERT INTO availability (id, user_id, event_type_id, day_of_week, start_time, end_time, timezone, created_at)
       VALUES (?, ?, ?, ?, '09:00', '17:00', 'UTC', ?)`
    );
    for (let day = 1; day <= 5; day++) {
      insertAvail.run(newId('avail'), input.ownerId, id, day, nowIso);
    }

    return db.prepare('SELECT * FROM event_types WHERE id = ?').get(id) as unknown as EventTypeRow;
  });

  writeAuditLog(input.actorUid, input.actorEmail, 'EVENT_TYPE_CREATED', 'event_type', created.id, {
    slug: created.slug,
    title: created.title,
    durationMinutes: created.duration_minutes,
  });

  broadcastRealtimeEvent('event_type:created', created.id, { eventType: created });
  return created;
}

export function getEventTypeSchedule(eventTypeIdOrSlug: string): {
  eventType: EventTypeRow;
  availability: Array<{
    id: string;
    day_of_week: number;
    start_time: string;
    end_time: string;
    timezone: string;
  }>;
} {
  const db = getDb();
  const eventType = db
    .prepare('SELECT * FROM event_types WHERE id = ? OR slug = ? LIMIT 1')
    .get(eventTypeIdOrSlug, eventTypeIdOrSlug) as unknown as EventTypeRow | undefined;
  if (!eventType) {
    throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Event type not found.');
  }

  const rows = db
    .prepare(
      `SELECT id, day_of_week, start_time, end_time, timezone
       FROM availability
       WHERE event_type_id = ?
       ORDER BY day_of_week ASC, start_time ASC`
    )
    .all(eventType.id) as unknown as Array<{
    id: string;
    day_of_week: number;
    start_time: string;
    end_time: string;
    timezone: string;
  }>;

  return { eventType, availability: rows };
}

export function updateEventTypeSchedule(input: {
  eventTypeIdOrSlug: string;
  actorId: string;
  actorUid: string | null;
  actorEmail: string;
  actorRole: string;
  windows: Array<{ dayOfWeek: number; startTime: string; endTime: string; timezone?: string }>;
}): {
  eventTypeId: string;
  availability: Array<{
    id: string;
    day_of_week: number;
    start_time: string;
    end_time: string;
    timezone: string;
  }>;
} {
  const db = getDb();
  const nowIso = new Date().toISOString();

  const updated = withTransaction(db, () => {
    const eventType = db
      .prepare('SELECT * FROM event_types WHERE id = ? OR slug = ? LIMIT 1')
      .get(input.eventTypeIdOrSlug, input.eventTypeIdOrSlug) as unknown as EventTypeRow | undefined;
    if (!eventType) {
      throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Event type not found.');
    }

    const owner = db.prepare('SELECT email FROM users WHERE id = ?').get(eventType.owner_id) as { email: string };
    const allowed =
      input.actorRole === 'ADMIN' ||
      input.actorId === eventType.owner_id ||
      input.actorEmail.toLowerCase() === owner.email.toLowerCase();
    if (!allowed) {
      throw new DomainError(403, 'FORBIDDEN', 'Only the event type owner or admin may modify availability schedules.');
    }

    for (const w of input.windows) {
      if (w.startTime >= w.endTime) {
        throw new DomainError(400, 'INVALID_WINDOW', `Start time (${w.startTime}) must precede end time (${w.endTime}).`);
      }
    }

    db.prepare('DELETE FROM availability WHERE event_type_id = ?').run(eventType.id);
    const ins = db.prepare(
      `INSERT INTO availability (id, user_id, event_type_id, day_of_week, start_time, end_time, timezone, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
    );
    for (const w of input.windows) {
      ins.run(newId('avail'), eventType.owner_id, eventType.id, w.dayOfWeek, w.startTime, w.endTime, w.timezone || 'UTC', nowIso);
    }

    const rows = db
      .prepare(
        `SELECT id, day_of_week, start_time, end_time, timezone
         FROM availability WHERE event_type_id = ? ORDER BY day_of_week ASC, start_time ASC`
      )
      .all(eventType.id) as unknown as Array<{
      id: string;
      day_of_week: number;
      start_time: string;
      end_time: string;
      timezone: string;
    }>;

    return { eventTypeId: eventType.id, availability: rows };
  });

  writeAuditLog(input.actorUid, input.actorEmail, 'SCHEDULE_UPDATED', 'event_type', updated.eventTypeId, {
    windowsCount: input.windows.length,
  });

  return updated;
}

export async function rescheduleBooking(input: {
  bookingId: string;
  newStartTime: string;
  reason?: string;
  actorRole: 'HOST' | 'ATTENDEE';
  actorEmail: string;
  actorUid?: string | null;
}): Promise<{
  booking: BookingRow;
  commitment: CommitmentRow | null;
  oldSlotRecoveryInitiated: boolean;
  invitedWaitlistEntry: Record<string, unknown> | null;
  waitlistActionToken?: string;
}> {
  const db = getDb();
  const startDate = new Date(input.newStartTime);
  if (Number.isNaN(startDate.getTime())) {
    throw new DomainError(400, 'INVALID_START_TIME', 'Invalid ISO-8601 newStartTime.');
  }

  const nowDate = new Date();
  const nowIso = nowDate.toISOString();

  const tx = withTransaction(db, () => {
    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(input.bookingId) as unknown as
      | BookingRow
      | undefined;
    if (!booking) {
      throw new DomainError(404, 'BOOKING_NOT_FOUND', 'Booking not found.');
    }
    if (booking.status === 'CANCELLED' || booking.status === 'COMPLETED' || booking.status === 'EXPIRED') {
      throw new DomainError(409, 'BOOKING_CLOSED', `Cannot reschedule a ${booking.status} booking.`);
    }

    const eventType = db.prepare('SELECT * FROM event_types WHERE id = ?').get(booking.event_type_id) as unknown as EventTypeRow;
    const newStartIso = startDate.toISOString();
    const newEndIso = new Date(startDate.getTime() + eventType.duration_minutes * 60_000).toISOString();

    if (newStartIso === booking.start_time && newEndIso === booking.end_time) {
      throw new DomainError(400, 'SAME_SLOT', 'New time matches the current booking slot.');
    }

    // Ensure target slot has no active overlapping lock
    const overlap = db
      .prepare(
        `SELECT id FROM slot_locks
         WHERE host_id = ? AND lock_status = 'ACTIVE' AND slot_start < ? AND slot_end > ? LIMIT 1`
      )
      .get(booking.host_id, newEndIso, newStartIso);
    if (overlap) {
      throw new DomainError(409, 'SLOT_UNAVAILABLE', 'Target reschedule slot is already booked or held.');
    }

    // Release or transfer the old slot lock & invite waitlisted users on the vacated old slot
    const oldRecovery = advanceWaitlistQueueInTx(
      booking.event_type_id,
      booking.host_id,
      booking.start_time,
      booking.end_time
    );

    // Acquire atomic lock on new slot
    try {
      db.prepare(
        `INSERT INTO slot_locks (id, host_id, slot_start, slot_end, booking_id, locked_by_email, lock_status, expires_at, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, 'ACTIVE', NULL, ?, ?)`
      ).run(newId('lck'), booking.host_id, newStartIso, newEndIso, booking.id, booking.attendee_email, nowIso, nowIso);
    } catch {
      throw new DomainError(409, 'SLOT_LOCK_CONFLICT', 'Concurrent booking conflict on target reschedule slot.');
    }

    // Recalculate commitment deadline for the new meeting time
    const leadMs = eventType.commitment_lead_hours * 3600_000;
    let deadlineMs = startDate.getTime() - leadMs;
    if (deadlineMs <= nowDate.getTime()) {
      deadlineMs = Math.max(nowDate.getTime() + 5 * 60_000, Math.min(startDate.getTime(), nowDate.getTime() + 60 * 60_000));
    }
    const deadlineIso = new Date(deadlineMs).toISOString();
    const reminderMs = Math.max(nowDate.getTime() + 60_000, deadlineMs - eventType.reminder_lead_hours * 3600_000);
    const reminderIso = new Date(reminderMs).toISOString();

    db.prepare(
      `UPDATE bookings
       SET start_time = ?, end_time = ?, status = 'PENDING_COMMITMENT', commitment_status = 'PENDING',
           commitment_deadline = ?, calendar_sync_status = 'PENDING', updated_at = ?
       WHERE id = ?`
    ).run(newStartIso, newEndIso, deadlineIso, nowIso, booking.id);

    const commitment = db.prepare('SELECT * FROM commitments WHERE booking_id = ?').get(booking.id) as unknown as
      | CommitmentRow
      | undefined;
    if (commitment) {
      db.prepare(
        `UPDATE commitments
         SET host_status = 'PENDING', attendee_status = 'PENDING', overall_state = 'PENDING',
             color_signal = 'YELLOW', deadline_at = ?, reminder_sent_at = NULL,
             host_responded_at = NULL, attendee_responded_at = NULL, updated_at = ?
         WHERE id = ?`
      ).run(deadlineIso, nowIso, commitment.id);
      db.prepare('DELETE FROM commitment_responses WHERE commitment_id = ?').run(commitment.id);
    }

    const updatedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(booking.id) as unknown as BookingRow;
    const updatedCommitment = commitment
      ? (db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitment.id) as unknown as CommitmentRow)
      : null;

    return {
      oldStart: booking.start_time,
      booking: updatedBooking,
      commitment: updatedCommitment,
      deadlineIso,
      reminderIso,
      oldRecovery,
    };
  });

  if (tx.commitment) {
    cancelJobsForTarget(tx.commitment.id);
    scheduleJob({
      jobType: 'COMMITMENT_REMINDER',
      idempotencyKey: `commitment:${tx.commitment.id}:reminder:${Date.now()}`,
      targetId: tx.commitment.id,
      runAt: tx.reminderIso,
      payload: { bookingId: tx.booking.id, commitmentId: tx.commitment.id },
    });
    scheduleJob({
      jobType: 'COMMITMENT_DEADLINE',
      idempotencyKey: `commitment:${tx.commitment.id}:deadline:${Date.now()}`,
      targetId: tx.commitment.id,
      runAt: tx.deadlineIso,
      payload: { bookingId: tx.booking.id, commitmentId: tx.commitment.id },
    });
  }

  if (tx.oldRecovery.invitedEntry) {
    const entry = tx.oldRecovery.invitedEntry as { id: string; email: string; invitation_expires_at: string };
    scheduleJob({
      jobType: 'WAITLIST_EXPIRE',
      idempotencyKey: `waitlist:${entry.id}:expire`,
      targetId: entry.id,
      runAt: entry.invitation_expires_at,
      payload: { waitlistEntryId: entry.id },
    });
    createNotification({
      recipientEmail: entry.email,
      bookingId: tx.booking.id,
      type: 'WAITLIST_INVITED',
      title: 'Slot Available — Accept Invitation',
      message: `A slot opened due to a reschedule (${tx.oldStart}). Accept before ${entry.invitation_expires_at}.`,
    });
    broadcastRealtimeEvent('waitlist:invited', entry.id, { entry: tx.oldRecovery.invitedEntry });
  }

  const host = db.prepare('SELECT email FROM users WHERE id = ?').get(tx.booking.host_id) as { email: string };
  await syncCalendarSafely({
    bookingId: tx.booking.id,
    action: 'UPSERT',
    title: tx.booking.title,
    startTime: tx.booking.start_time,
    endTime: tx.booking.end_time,
    hostEmail: host.email,
    attendeeEmail: tx.booking.attendee_email,
  });

  createNotification({
    userId: tx.booking.host_id,
    recipientEmail: host.email,
    bookingId: tx.booking.id,
    type: 'BOOKING_RESCHEDULED',
    title: 'Meeting Rescheduled',
    message: `"${tx.booking.title}" moved to ${tx.booking.start_time} by ${input.actorRole}. Two-sided commitment reset.`,
  });
  createNotification({
    userId: tx.booking.attendee_id,
    recipientEmail: tx.booking.attendee_email,
    bookingId: tx.booking.id,
    type: 'BOOKING_RESCHEDULED',
    title: 'Meeting Rescheduled',
    message: `"${tx.booking.title}" moved to ${tx.booking.start_time}. Please re-confirm your commitment.`,
  });

  writeAuditLog(input.actorUid || null, input.actorEmail, 'BOOKING_RESCHEDULED', 'booking', tx.booking.id, {
    fromStart: tx.oldStart,
    toStart: tx.booking.start_time,
    reason: input.reason || 'Rescheduled',
    oldSlotRecoveryInitiated: Boolean(tx.oldRecovery.invitedEntry),
  });

  const refreshed = db.prepare('SELECT * FROM bookings WHERE id = ?').get(tx.booking.id) as unknown as BookingRow;
  broadcastRealtimeEvent('booking:rescheduled', refreshed.id, {
    booking: refreshed,
    commitment: tx.commitment,
  });

  return {
    booking: refreshed,
    commitment: tx.commitment,
    oldSlotRecoveryInitiated: Boolean(tx.oldRecovery.invitedEntry),
    invitedWaitlistEntry: tx.oldRecovery.invitedEntry,
    waitlistActionToken: tx.oldRecovery.waitlistToken,
  };
}

function escapeIcsText(val: string): string {
  return val.replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\r?\n/g, '\\n');
}

function formatIcsTimestamp(iso: string): string {
  return new Date(iso).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}Z$/, 'Z');
}

export function buildBookingIcs(bookingId: string): string {
  const db = getDb();
  const row = db
    .prepare(
      `SELECT b.*, h.name as host_name, h.email as host_email
       FROM bookings b
       JOIN users h ON b.host_id = h.id
       WHERE b.id = ?`
    )
    .get(bookingId) as unknown as (BookingRow & { host_name: string; host_email: string }) | undefined;

  if (!row) {
    throw new DomainError(404, 'BOOKING_NOT_FOUND', 'Booking not found.');
  }

  const statusLine = row.status === 'CANCELLED' ? 'CANCELLED' : 'CONFIRMED';
  const lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Kal.com Extended//Scheduling Engine//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    `UID:${row.id}@kal.com`,
    `DTSTAMP:${formatIcsTimestamp(row.updated_at || row.created_at)}`,
    `DTSTART:${formatIcsTimestamp(row.start_time)}`,
    `DTEND:${formatIcsTimestamp(row.end_time)}`,
    `SUMMARY:${escapeIcsText(row.title)}`,
    `DESCRIPTION:${escapeIcsText(row.notes || `Scheduled via Kal.com · Commitment: ${row.commitment_status}`)}`,
    `ORGANIZER;CN=${escapeIcsText(row.host_name)}:mailto:${row.host_email}`,
    `ATTENDEE;CN=${escapeIcsText(row.attendee_name)}:mailto:${row.attendee_email}`,
    `STATUS:${statusLine}`,
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return lines.join('\r\n') + '\r\n';
}

function isPrivateOrForbiddenIp(ip: string): boolean {
  if (net.isIPv4(ip)) {
    const parts = ip.split('.').map(Number);
    if (parts[0] === 10) return true;
    if (parts[0] === 127) return true;
    if (parts[0] === 0) return true;
    if (parts[0] === 169 && parts[1] === 254) return true;
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return true;
    if (parts[0] === 192 && parts[1] === 168) return true;
    return false;
  }
  if (net.isIPv6(ip)) {
    const lower = ip.toLowerCase();
    return (
      lower === '::1' ||
      lower === '::' ||
      lower.startsWith('fe80:') ||
      lower.startsWith('fc') ||
      lower.startsWith('fd') ||
      lower.startsWith('::ffff:127.') ||
      lower.startsWith('::ffff:10.') ||
      lower.startsWith('::ffff:169.254.') ||
      lower.startsWith('::ffff:192.168.')
    );
  }
  return false;
}

export function validateSafeWebhookUrl(rawUrl: string): string {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new DomainError(400, 'INVALID_WEBHOOK_URL', 'Webhook subscriberUrl must be a valid URL.');
  }

  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
    throw new DomainError(400, 'INVALID_WEBHOOK_SCHEME', 'Webhook subscriberUrl must use http:// or https://.');
  }
  if (parsed.username || parsed.password) {
    throw new DomainError(400, 'INVALID_WEBHOOK_CREDENTIALS', 'Webhook URL cannot contain embedded credentials.');
  }

  const host = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (
    host === 'localhost' ||
    host.endsWith('.localhost') ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    isPrivateOrForbiddenIp(host)
  ) {
    throw new DomainError(
      400,
      'FORBIDDEN_WEBHOOK_HOST',
      'Webhook subscriberUrl cannot target localhost, private, or link-local metadata addresses.'
    );
  }

  return parsed.toString();
}

export function createWebhookSubscription(input: {
  userId: string;
  actorUid: string | null;
  actorEmail: string;
  eventTypeId?: string | null;
  subscriberUrl: string;
  eventTriggers: string[];
}): Record<string, unknown> {
  const safeUrl = validateSafeWebhookUrl(input.subscriberUrl);
  const db = getDb();
  const id = newId('whk');
  const nowIso = new Date().toISOString();
  const secret = `whsec_${crypto.randomBytes(24).toString('hex')}`;

  if (input.eventTypeId) {
    const et = db.prepare('SELECT id FROM event_types WHERE id = ? OR slug = ?').get(input.eventTypeId, input.eventTypeId) as
      | { id: string }
      | undefined;
    if (!et) {
      throw new DomainError(404, 'EVENT_TYPE_NOT_FOUND', 'Referenced event type not found.');
    }
    input.eventTypeId = et.id;
  }

  db.prepare(
    `INSERT INTO webhooks (id, user_id, event_type_id, subscriber_url, event_triggers_json, secret, active, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)`
  ).run(id, input.userId, input.eventTypeId || null, safeUrl, JSON.stringify(input.eventTriggers), secret, nowIso, nowIso);

  writeAuditLog(input.actorUid, input.actorEmail, 'WEBHOOK_CREATED', 'webhook', id, {
    subscriberUrl: safeUrl,
    triggers: input.eventTriggers,
  });

  return db
    .prepare('SELECT id, user_id, event_type_id, subscriber_url, event_triggers_json, active, created_at FROM webhooks WHERE id = ?')
    .get(id) as Record<string, unknown>;
}


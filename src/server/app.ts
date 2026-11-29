import express, { type Request, type Response } from 'express';
import type { SQLInputValue } from 'node:sqlite';
import { z } from 'zod';
import swaggerUi from 'swagger-ui-express';
import {
  apiRateLimiter,
  optionalAuth,
  originGuard,
  requireAuth,
  signActionToken,
  verifyActionToken,
  verifyWebhookSignature,
  type AuthRequest,
} from './auth.ts';
import { config } from './config.ts';
import { getDb, newId } from './db.ts';
import {
  acceptWaitlistInvitation,
  buildBookingIcs,
  cancelBookingAndRecoverSlot,
  computeAvailableSlots,
  createBooking,
  createEventType,
  createNotification,
  createWebhookSubscription,
  declineOrExpireWaitlistInvitation,
  DomainError,
  getEventTypeSchedule,
  joinWaitlist,
  processCommitmentExpiration,
  rescheduleBooking,
  respondToCommitment,
  scheduleJob,
  updateEventTypeSchedule,
  writeAuditLog,
  type BookingRow,
  type CommitmentRow,
  type EventTypeRow,
} from './engine.ts';
import { AIServiceUnavailableError, runMeetingIntelligencePipeline } from './ai.ts';
import { openApiSpec } from './openapi.ts';
import { broadcastRealtimeEvent } from './realtime.ts';
import { processDueJobs } from './worker.ts';

function getActionTokenFromReq(req: Request): string | null {
  const headerToken = req.headers['x-action-token'];
  if (typeof headerToken === 'string' && headerToken.trim()) {
    return headerToken.trim();
  }
  const queryToken = req.query.token;
  if (typeof queryToken === 'string' && queryToken.trim()) {
    return queryToken.trim();
  }
  return null;
}

function authorizeBookingActor(
  req: AuthRequest,
  bookingId: string,
  allowedRoles: Array<'HOST' | 'ATTENDEE' | 'ADMIN'> = ['HOST', 'ATTENDEE', 'ADMIN']
): { actorRole: 'HOST' | 'ATTENDEE'; actorEmail: string; actorUid: string | null } {
  const db = getDb();
  const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(bookingId) as unknown as BookingRow | undefined;
  if (!booking) {
    throw new DomainError(404, 'BOOKING_NOT_FOUND', 'Booking not found.');
  }
  const host = db.prepare('SELECT id, email FROM users WHERE id = ?').get(booking.host_id) as {
    id: string;
    email: string;
  };

  // 1. Check signed single-purpose action token
  const rawToken = getActionTokenFromReq(req);
  if (rawToken) {
    const parsed = verifyActionToken(rawToken);
    if (parsed) {
      if (parsed.purpose === 'BOOKING_ACCESS' && parsed.resourceId === booking.id) {
        const role = parsed.actorRole === 'HOST' ? 'HOST' : 'ATTENDEE';
        if (allowedRoles.includes(role)) {
          return { actorRole: role, actorEmail: parsed.actorEmail, actorUid: null };
        }
      }
      if (parsed.purpose === 'COMMITMENT') {
        const commitment = db.prepare('SELECT id FROM commitments WHERE booking_id = ?').get(booking.id) as
          | { id: string }
          | undefined;
        if (commitment && parsed.resourceId === commitment.id) {
          const role = parsed.actorRole === 'HOST' ? 'HOST' : 'ATTENDEE';
          if (allowedRoles.includes(role)) {
            return { actorRole: role, actorEmail: parsed.actorEmail, actorUid: null };
          }
        }
      }
      if (!req.authUser) {
        throw new DomainError(403, 'FORBIDDEN', 'Action token is not authorized for this booking.');
      }
    }
  }

  // 2. Check authenticated Firebase user ownership / admin RBAC
  if (!req.authUser) {
    throw new DomainError(401, 'UNAUTHORIZED', 'Authentication or valid signed action token required.');
  }

  const email = req.authUser.email.toLowerCase();
  if (email === host.email.toLowerCase() && allowedRoles.includes('HOST')) {
    return { actorRole: 'HOST', actorEmail: email, actorUid: req.authUser.uid };
  }
  if (email === booking.attendee_email.toLowerCase() && allowedRoles.includes('ATTENDEE')) {
    return { actorRole: 'ATTENDEE', actorEmail: email, actorUid: req.authUser.uid };
  }
  if (req.authUser.role === 'ADMIN' && allowedRoles.includes('ADMIN')) {
    return { actorRole: 'HOST', actorEmail: email, actorUid: req.authUser.uid };
  }

  throw new DomainError(403, 'FORBIDDEN', 'You are not authorized to access or mutate this booking.');
}

export function asyncHandler(
  fn: (req: AuthRequest, res: Response, next: express.NextFunction) => Promise<void> | void
) {
  return (req: AuthRequest, res: Response, next: express.NextFunction) => {
    Promise.resolve(fn(req, res, next)).catch(next);
  };
}

export function createApiApp(): express.Express {
  const app = express();
  app.set('trust proxy', 1);

  app.use(express.json({ limit: '1mb' }));
  app.use('/api', apiRateLimiter);
  app.use('/api', originGuard);
  app.use('/api', optionalAuth);

  // OpenAPI JSON & Swagger UI
  app.get('/api/openapi.json', (_req, res) => {
    res.json(openApiSpec);
  });
  app.use('/api/docs', swaggerUi.serve, swaggerUi.setup(openApiSpec));

  // Health
  app.get('/api/health', asyncHandler(async (_req, res) => {
    let agentServiceOnline = false;
    let agents: unknown[] = [];
    try {
      const r = await fetch(`${config.fetchAgentUrl}/health`, { signal: AbortSignal.timeout(1000) });
      if (r.ok) {
        const j = (await r.json()) as { agents?: unknown[] };
        agentServiceOnline = true;
        agents = j.agents || [];
      }
    } catch {
      agentServiceOnline = false;
    }
    res.json({ status: 'ok', agentServiceOnline, agents, timestamp: new Date().toISOString() });
  }));

  // Current authenticated user profile
  app.get('/api/auth/me', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const profile = db
      .prepare('SELECT id, email, name, role, timezone, created_at FROM users WHERE id = ?')
      .get(req.authUser!.id);
    res.json({ user: profile || req.authUser });
  });

  const updateProfileSchema = z.object({
    name: z.string().min(1).max(120).optional(),
    timezone: z.string().min(2).max(64).optional(),
  });

  app.patch('/api/auth/me', requireAuth, (req: AuthRequest, res) => {
    const parsed = updateProfileSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid profile update', details: parsed.error.flatten() });
      return;
    }
    const db = getDb();
    const current = db.prepare('SELECT id, name, timezone FROM users WHERE id = ?').get(req.authUser!.id) as {
      id: string;
      name: string;
      timezone: string;
    };
    const now = new Date().toISOString();
    db.prepare('UPDATE users SET name = ?, timezone = ?, updated_at = ? WHERE id = ?').run(
      parsed.data.name?.trim() || current.name,
      parsed.data.timezone?.trim() || current.timezone,
      now,
      current.id
    );
    const updated = db
      .prepare('SELECT id, email, name, role, timezone, created_at FROM users WHERE id = ?')
      .get(current.id);
    res.json({ user: updated });
  });

  // Live Dashboard Insights (100% computed from real database tables)
  app.get('/api/insights', (_req, res) => {
    const db = getDb();
    const totalBookings = (db.prepare('SELECT COUNT(*) as cnt FROM bookings').get() as { cnt: number }).cnt;
    const committedCount = (
      db.prepare(`SELECT COUNT(*) as cnt FROM commitments WHERE overall_state = 'COMMITTED'`).get() as { cnt: number }
    ).cnt;
    const pendingCount = (
      db.prepare(`SELECT COUNT(*) as cnt FROM commitments WHERE overall_state = 'PENDING'`).get() as { cnt: number }
    ).cnt;
    const cancelledOrExpired = (
      db.prepare(`SELECT COUNT(*) as cnt FROM bookings WHERE status IN ('CANCELLED', 'EXPIRED')`).get() as {
        cnt: number;
      }
    ).cnt;
    const recoveredCount = (
      db.prepare(`SELECT COUNT(*) as cnt FROM waitlist_entries WHERE status = 'ACCEPTED'`).get() as { cnt: number }
    ).cnt;
    const summariesCount = (db.prepare('SELECT COUNT(*) as cnt FROM meeting_summaries').get() as { cnt: number }).cnt;

    const recentBookings = db
      .prepare(
        `SELECT substr(created_at, 1, 10) as day, COUNT(*) as count
         FROM bookings
         GROUP BY substr(created_at, 1, 10)
         ORDER BY day ASC
         LIMIT 14`
      )
      .all() as Array<{ day: string; count: number }>;

    res.json({
      eventsCreated: totalBookings,
      eventsCommitted: committedCount,
      awaitingCommitment: pendingCount,
      rescheduledOrCancelled: cancelledOrExpired,
      slotsRecovered: recoveredCount,
      summariesGenerated: summariesCount,
      commitmentRate: totalBookings > 0 ? Math.round((committedCount / totalBookings) * 100) : 0,
      series: recentBookings,
    });
  });

  // Event Types
  app.get('/api/event-types', (_req, res) => {
    const db = getDb();
    const rows = db
      .prepare(
        `SELECT et.*, u.name as host_name, u.email as host_email
         FROM event_types et
         JOIN users u ON et.owner_id = u.id
         WHERE et.is_active = 1
         ORDER BY et.member_count ASC`
      )
      .all();
    res.json({ eventTypes: rows });
  });

  const updateCommitmentConfigSchema = z.object({
    commitmentLeadHours: z.number().int().min(0).max(720),
    reminderLeadHours: z.number().int().min(0).max(168),
    nonResponsePolicy: z.enum(['AUTO_CANCEL_AND_RECOVER', 'AUTO_CANCEL_NO_RECOVER', 'NOTIFY_HOST_ONLY']),
    waitlistAcceptMinutes: z.number().int().min(1).max(1440),
    waitlistPriorityMode: z.enum(['FIFO', 'PRIORITY_FIRST']),
  });

  app.patch('/api/event-types/:id/commitment-config', requireAuth, (req: AuthRequest, res) => {
    const parsed = updateCommitmentConfigSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid configuration payload', details: parsed.error.flatten() });
      return;
    }
    const db = getDb();
    const et = db.prepare('SELECT * FROM event_types WHERE id = ? OR slug = ?').get(req.params.id, req.params.id) as
      | EventTypeRow
      | undefined;
    if (!et) {
      res.status(404).json({ error: 'Event type not found' });
      return;
    }

    const owner = db.prepare('SELECT email FROM users WHERE id = ?').get(et.owner_id) as { email: string };
    const isOwnerOrAdmin =
      req.authUser!.role === 'ADMIN' || req.authUser!.email.toLowerCase() === owner.email.toLowerCase();
    if (!isOwnerOrAdmin) {
      res.status(403).json({ error: 'Only the event type owner or admin may modify commitment policies.' });
      return;
    }

    const now = new Date().toISOString();
    db.prepare(
      `UPDATE event_types
       SET commitment_lead_hours = ?, reminder_lead_hours = ?, non_response_policy = ?,
           waitlist_accept_minutes = ?, waitlist_priority_mode = ?, updated_at = ?
       WHERE id = ?`
    ).run(
      parsed.data.commitmentLeadHours,
      parsed.data.reminderLeadHours,
      parsed.data.nonResponsePolicy,
      parsed.data.waitlistAcceptMinutes,
      parsed.data.waitlistPriorityMode,
      now,
      et.id
    );

    writeAuditLog(req.authUser!.uid, req.authUser!.email, 'COMMITMENT_CONFIG_UPDATED', 'event_type', et.id, parsed.data);
    const updated = db.prepare('SELECT * FROM event_types WHERE id = ?').get(et.id);
    res.json({ eventType: updated });
  });

  const createEventTypeSchema = z.object({
    slug: z.string().min(2).max(64),
    title: z.string().min(2).max(140),
    description: z.string().max(1000).default('Scheduled via Kal.com'),
    durationMinutes: z.number().int().min(5).max(480).default(30),
    teamName: z.string().min(1).max(80).default('Personal'),
    memberCount: z.number().int().min(1).max(500).optional(),
    commitmentLeadHours: z.number().int().min(0).max(720).optional(),
    reminderLeadHours: z.number().int().min(0).max(168).optional(),
    nonResponsePolicy: z.enum(['AUTO_CANCEL_AND_RECOVER', 'AUTO_CANCEL_NO_RECOVER', 'NOTIFY_HOST_ONLY']).optional(),
    waitlistAcceptMinutes: z.number().int().min(1).max(1440).optional(),
    waitlistPriorityMode: z.enum(['FIFO', 'PRIORITY_FIRST']).optional(),
  });

  app.post('/api/event-types', requireAuth, (req: AuthRequest, res) => {
    const parsed = createEventTypeSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid event type payload', details: parsed.error.flatten() });
      return;
    }
    const eventType = createEventType({
      ownerId: req.authUser!.id,
      actorUid: req.authUser!.uid,
      actorEmail: req.authUser!.email,
      slug: parsed.data.slug,
      title: parsed.data.title,
      description: parsed.data.description,
      durationMinutes: parsed.data.durationMinutes,
      teamName: parsed.data.teamName,
      memberCount: parsed.data.memberCount,
      commitmentLeadHours: parsed.data.commitmentLeadHours,
      reminderLeadHours: parsed.data.reminderLeadHours,
      nonResponsePolicy: parsed.data.nonResponsePolicy,
      waitlistAcceptMinutes: parsed.data.waitlistAcceptMinutes,
      waitlistPriorityMode: parsed.data.waitlistPriorityMode,
    });
    res.status(201).json({ eventType });
  });

  const updateEventTypeSchema = z.object({
    title: z.string().min(2).max(140).optional(),
    description: z.string().max(1000).optional(),
    durationMinutes: z.number().int().min(5).max(480).optional(),
    teamName: z.string().min(1).max(80).optional(),
  });

  app.patch('/api/event-types/:id', requireAuth, (req: AuthRequest, res) => {
    const parsed = updateEventTypeSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid event type update', details: parsed.error.flatten() });
      return;
    }
    const db = getDb();
    const et = db.prepare('SELECT * FROM event_types WHERE id = ? OR slug = ?').get(req.params.id, req.params.id) as
      | EventTypeRow
      | undefined;
    if (!et) {
      res.status(404).json({ error: 'Event type not found' });
      return;
    }
    const owner = db.prepare('SELECT email FROM users WHERE id = ?').get(et.owner_id) as { email: string };
    if (req.authUser!.role !== 'ADMIN' && req.authUser!.email.toLowerCase() !== owner.email.toLowerCase()) {
      res.status(403).json({ error: 'Only the event type owner or admin may modify this event type.' });
      return;
    }
    const now = new Date().toISOString();
    db.prepare(
      `UPDATE event_types
       SET title = ?, description = ?, duration_minutes = ?, team_name = ?, updated_at = ?
       WHERE id = ?`
    ).run(
      parsed.data.title?.trim() ?? et.title,
      parsed.data.description?.trim() ?? et.description,
      parsed.data.durationMinutes ?? et.duration_minutes,
      parsed.data.teamName?.trim() ?? et.team_name,
      now,
      et.id
    );
    writeAuditLog(req.authUser!.uid, req.authUser!.email, 'EVENT_TYPE_UPDATED', 'event_type', et.id, parsed.data);
    res.json({ eventType: db.prepare('SELECT * FROM event_types WHERE id = ?').get(et.id) });
  });

  app.delete('/api/event-types/:id', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const et = db.prepare('SELECT * FROM event_types WHERE id = ? OR slug = ?').get(req.params.id, req.params.id) as
      | EventTypeRow
      | undefined;
    if (!et) {
      res.status(404).json({ error: 'Event type not found' });
      return;
    }
    const owner = db.prepare('SELECT email FROM users WHERE id = ?').get(et.owner_id) as { email: string };
    if (req.authUser!.role !== 'ADMIN' && req.authUser!.email.toLowerCase() !== owner.email.toLowerCase()) {
      res.status(403).json({ error: 'Only the event type owner or admin may archive this event type.' });
      return;
    }
    db.prepare('UPDATE event_types SET is_active = 0, updated_at = ? WHERE id = ?').run(new Date().toISOString(), et.id);
    writeAuditLog(req.authUser!.uid, req.authUser!.email, 'EVENT_TYPE_ARCHIVED', 'event_type', et.id, {});
    res.json({ archived: true, id: et.id });
  });

  // Schedules / Weekly Availability CRUD
  app.get('/api/schedules/:eventTypeId', (req, res) => {
    const result = getEventTypeSchedule(req.params.eventTypeId);
    res.json(result);
  });

  const updateScheduleSchema = z.object({
    windows: z
      .array(
        z.object({
          dayOfWeek: z.number().int().min(0).max(6),
          startTime: z.string().regex(/^\d{2}:\d{2}$/),
          endTime: z.string().regex(/^\d{2}:\d{2}$/),
          timezone: z.string().min(2).max(64).optional(),
        })
      )
      .max(35),
  });

  app.put('/api/schedules/:eventTypeId', requireAuth, (req: AuthRequest, res) => {
    const parsed = updateScheduleSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid schedule windows', details: parsed.error.flatten() });
      return;
    }
    const result = updateEventTypeSchedule({
      eventTypeIdOrSlug: req.params.eventTypeId,
      actorId: req.authUser!.id,
      actorUid: req.authUser!.uid,
      actorEmail: req.authUser!.email,
      actorRole: req.authUser!.role,
      windows: parsed.data.windows,
    });
    res.json(result);
  });

  // Availability check
  app.get('/api/availability', (req, res) => {
    const eventTypeId = String(req.query.eventTypeId || '');
    const date = String(req.query.date || new Date().toISOString().slice(0, 10));
    if (!eventTypeId) {
      res.status(400).json({ error: 'eventTypeId query parameter is required.' });
      return;
    }
    const result = computeAvailableSlots(eventTypeId, date);
    res.json(result);
  });

  // Bookings list (auth-scoped: returns bookings where caller is host or attendee, or all if ADMIN)
  app.get('/api/bookings', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const page = Math.max(1, Number(req.query.page || 1));
    const limit = Math.min(50, Math.max(1, Number(req.query.limit || 20)));
    const offset = (page - 1) * limit;
    const email = req.authUser!.email.toLowerCase();
    const isAdmin = req.authUser!.role === 'ADMIN';

    const whereClause = isAdmin ? '' : 'WHERE (LOWER(b.attendee_email) = ? OR LOWER(h.email) = ?)';
    const params = isAdmin ? [] : [email, email];

    const rows = db
      .prepare(
        `SELECT b.*,
                h.name as host_name, h.email as host_email,
                et.team_name, et.team_url, et.slug as event_slug, et.duration_minutes,
                c.id as commitment_id, c.host_status, c.attendee_status, c.overall_state as commitment_overall_state,
                c.color_signal, c.deadline_at as commitment_deadline_at, c.non_response_policy,
                c.host_responded_at, c.attendee_responded_at,
                (SELECT COUNT(*) FROM waitlist_entries w WHERE w.event_type_id = b.event_type_id AND w.slot_start = b.start_time AND w.slot_end = b.end_time AND w.status IN ('WAITING', 'INVITED')) as waitlist_count
         FROM bookings b
         JOIN users h ON b.host_id = h.id
         JOIN event_types et ON b.event_type_id = et.id
         LEFT JOIN commitments c ON c.booking_id = b.id
         ${whereClause}
         ORDER BY b.created_at DESC
         LIMIT ? OFFSET ?`
      )
      .all(...params, limit, offset);

    res.json({ bookings: rows, page, limit });
  });

  // Create booking
  const createBookingSchema = z.object({
    eventTypeId: z.string().min(1).max(128),
    startTime: z.string().datetime(),
    attendeeName: z.string().min(1).max(120),
    attendeeEmail: z.string().email().max(254),
    title: z.string().min(1).max(200).optional(),
    notes: z.string().max(2000).optional(),
    timezone: z.string().min(2).max(64).optional(),
    commitmentWindowSeconds: z.number().int().min(15).max(3600).optional(),
  });

  app.post('/api/bookings', asyncHandler(async (req: AuthRequest, res) => {
    const parsed = createBookingSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Validation failed', details: parsed.error.flatten() });
      return;
    }

    const result = await createBooking({
      eventTypeIdOrSlug: parsed.data.eventTypeId,
      startTime: parsed.data.startTime,
      attendeeName: parsed.data.attendeeName,
      attendeeEmail: parsed.data.attendeeEmail,
      title: parsed.data.title,
      notes: parsed.data.notes,
      timezone: parsed.data.timezone,
      actorUid: req.authUser?.uid || null,
      commitmentWindowSeconds: parsed.data.commitmentWindowSeconds,
    });

    res.status(201).json(result);
  }));

  // Get single booking with full history & intelligence
  app.get('/api/bookings/:id', (req: AuthRequest, res) => {
    const authCtx = authorizeBookingActor(req, req.params.id);
    const db = getDb();

    const booking = db
      .prepare(
        `SELECT b.*, h.name as host_name, h.email as host_email, et.team_name, et.slug as event_slug
         FROM bookings b
         JOIN users h ON b.host_id = h.id
         JOIN event_types et ON b.event_type_id = et.id
         WHERE b.id = ?`
      )
      .get(req.params.id);

    const commitment = db.prepare('SELECT * FROM commitments WHERE booking_id = ?').get(req.params.id);
    const commitmentResponses = db
      .prepare('SELECT * FROM commitment_responses WHERE booking_id = ? ORDER BY responded_at ASC')
      .all(req.params.id);
    const cancellationLogs = db
      .prepare('SELECT * FROM cancellation_logs WHERE booking_id = ? ORDER BY created_at DESC')
      .all(req.params.id);
    const transcripts = db
      .prepare('SELECT * FROM meeting_transcripts WHERE booking_id = ? ORDER BY created_at DESC')
      .all(req.params.id);
    const summaries = db
      .prepare('SELECT * FROM meeting_summaries WHERE booking_id = ? ORDER BY created_at DESC')
      .all(req.params.id);
    const actionItems = db
      .prepare('SELECT * FROM action_items WHERE booking_id = ? ORDER BY created_at ASC')
      .all(req.params.id);

    res.json({
      viewerRole: authCtx.actorRole,
      booking,
      commitment,
      commitmentResponses,
      cancellationLogs,
      transcripts,
      summaries,
      actionItems,
    });
  });

  const updateBookingSchema = z.object({
    title: z.string().min(1).max(200).optional(),
    notes: z.string().max(2000).optional(),
  });

  app.patch('/api/bookings/:id', (req: AuthRequest, res) => {
    const authCtx = authorizeBookingActor(req, req.params.id);
    const parsed = updateBookingSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid update payload', details: parsed.error.flatten() });
      return;
    }
    const db = getDb();
    const current = db.prepare('SELECT * FROM bookings WHERE id = ?').get(req.params.id) as unknown as BookingRow;
    const now = new Date().toISOString();
    db.prepare('UPDATE bookings SET title = ?, notes = ?, updated_at = ? WHERE id = ?').run(
      parsed.data.title ?? current.title,
      parsed.data.notes ?? current.notes,
      now,
      current.id
    );
    writeAuditLog(authCtx.actorUid, authCtx.actorEmail, 'BOOKING_UPDATED', 'booking', current.id, parsed.data);
    res.json({ booking: db.prepare('SELECT * FROM bookings WHERE id = ?').get(current.id) });
  });

  // Cancel booking
  const cancelSchema = z.object({
    reason: z.string().min(1).max(500).default('Cancelled by participant'),
  });

  app.post('/api/bookings/:id/cancel', asyncHandler(async (req: AuthRequest, res) => {
    const authCtx = authorizeBookingActor(req, req.params.id);
    const parsed = cancelSchema.safeParse(req.body || {});
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid cancellation reason', details: parsed.error.flatten() });
      return;
    }

    const result = await cancelBookingAndRecoverSlot({
      bookingId: req.params.id,
      actorRole: authCtx.actorRole,
      actorEmail: authCtx.actorEmail,
      actorUid: authCtx.actorUid,
      triggerSource: 'MANUAL_CANCEL',
      reason: parsed.data.reason,
    });

    res.json(result);
  }));

  const rescheduleSchema = z.object({
    newStartTime: z.string().datetime(),
    reason: z.string().max(500).optional(),
  });

  app.post('/api/bookings/:id/reschedule', asyncHandler(async (req: AuthRequest, res) => {
    const authCtx = authorizeBookingActor(req, req.params.id);
    const parsed = rescheduleSchema.safeParse(req.body || {});
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid reschedule payload', details: parsed.error.flatten() });
      return;
    }
    const result = await rescheduleBooking({
      bookingId: req.params.id,
      newStartTime: parsed.data.newStartTime,
      reason: parsed.data.reason,
      actorRole: authCtx.actorRole,
      actorEmail: authCtx.actorEmail,
      actorUid: authCtx.actorUid,
    });
    res.json(result);
  }));

  app.get('/api/bookings/:id/ics', (req: AuthRequest, res) => {
    authorizeBookingActor(req, req.params.id);
    const ics = buildBookingIcs(req.params.id);
    res.setHeader('Content-Type', 'text/calendar; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="kal-${req.params.id}.ics"`);
    res.send(ics);
  });

  // Commitment endpoints
  app.post('/api/commitments', requireAuth, (req: AuthRequest, res) => {
    const bookingId = String(req.body?.bookingId || '');
    if (!bookingId) {
      res.status(400).json({ error: 'bookingId is required.' });
      return;
    }
    authorizeBookingActor(req, bookingId, ['HOST', 'ADMIN']);
    const db = getDb();
    const commitment = db.prepare('SELECT * FROM commitments WHERE booking_id = ?').get(bookingId) as
      | CommitmentRow
      | undefined;
    if (!commitment) {
      res.status(404).json({ error: 'Commitment not found for booking.' });
      return;
    }
    res.json({ commitment });
  });

  const respondCommitmentSchema = z.object({
    decision: z.enum(['YES', 'NO']),
    reason: z.string().max(500).optional(),
    actorRole: z.enum(['HOST', 'ATTENDEE']).optional(),
  });

  app.post('/api/commitments/:id/respond', asyncHandler(async (req: AuthRequest, res) => {
    const parsed = respondCommitmentSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid commitment response', details: parsed.error.flatten() });
      return;
    }

    const db = getDb();
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(req.params.id) as
      | CommitmentRow
      | undefined;
    if (!commitment) {
      res.status(404).json({ error: 'Commitment request not found.' });
      return;
    }

    // Resolve actor via signed token or authenticated user
    let actorRole: 'HOST' | 'ATTENDEE' | null = null;
    let actorEmail = '';
    let actorUid: string | null = null;

    const rawToken = getActionTokenFromReq(req);
    if (rawToken) {
      const tokenPayload = verifyActionToken(rawToken);
      if (
        tokenPayload &&
        tokenPayload.purpose === 'COMMITMENT' &&
        tokenPayload.resourceId === commitment.id &&
        (tokenPayload.actorRole === 'HOST' || tokenPayload.actorRole === 'ATTENDEE')
      ) {
        actorRole = tokenPayload.actorRole;
        actorEmail = tokenPayload.actorEmail;
      }
    }

    if (!actorRole && req.authUser) {
      const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(commitment.booking_id) as unknown as BookingRow;
      const host = db.prepare('SELECT email FROM users WHERE id = ?').get(booking.host_id) as { email: string };
      const callerEmail = req.authUser.email.toLowerCase();

      if (callerEmail === host.email.toLowerCase() && callerEmail === booking.attendee_email.toLowerCase()) {
        actorRole = parsed.data.actorRole || 'HOST';
        actorEmail = callerEmail;
        actorUid = req.authUser.uid;
      } else if (callerEmail === host.email.toLowerCase()) {
        actorRole = 'HOST';
        actorEmail = callerEmail;
        actorUid = req.authUser.uid;
      } else if (callerEmail === booking.attendee_email.toLowerCase()) {
        actorRole = 'ATTENDEE';
        actorEmail = callerEmail;
        actorUid = req.authUser.uid;
      } else if (req.authUser.role === 'ADMIN' && parsed.data.actorRole) {
        actorRole = parsed.data.actorRole;
        actorEmail = callerEmail;
        actorUid = req.authUser.uid;
      }
    }

    if (!actorRole) {
      res.status(403).json({ error: 'You are not authorized to respond to this commitment.' });
      return;
    }

    const result = await respondToCommitment({
      commitmentId: commitment.id,
      actorRole,
      actorEmail,
      actorUid,
      decision: parsed.data.decision,
      reason: parsed.data.reason,
    });

    res.json(result);
  }));

  app.get('/api/commitments/:id/history', (req: AuthRequest, res) => {
    const db = getDb();
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(req.params.id) as
      | CommitmentRow
      | undefined;
    if (!commitment) {
      res.status(404).json({ error: 'Commitment not found.' });
      return;
    }
    authorizeBookingActor(req, commitment.booking_id);
    const responses = db
      .prepare('SELECT * FROM commitment_responses WHERE commitment_id = ? ORDER BY responded_at ASC')
      .all(commitment.id);
    res.json({ commitment, responses });
  });

  app.post('/api/commitments/:id/trigger-deadline', asyncHandler(async (req: AuthRequest, res) => {
    const db = getDb();
    const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(req.params.id) as
      | CommitmentRow
      | undefined;
    if (!commitment) {
      res.status(404).json({ error: 'Commitment not found.' });
      return;
    }
    authorizeBookingActor(req, commitment.booking_id);

    const nowIso = new Date().toISOString();
    db.prepare(
      `UPDATE scheduled_jobs SET status = 'CANCELLED', updated_at = ? WHERE target_id = ? AND status = 'PENDING'`
    ).run(nowIso, commitment.id);

    const outcome = await processCommitmentExpiration(commitment.id);
    const updatedCommitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(commitment.id);
    const updatedBooking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(commitment.booking_id) as
      | BookingRow
      | undefined;

    let invitedWaitlistEntry: Record<string, unknown> | null = null;
    let waitlistActionToken: string | undefined;
    if (updatedBooking) {
      const invited = db
        .prepare(
          `SELECT * FROM waitlist_entries
           WHERE event_type_id = ? AND slot_start = ? AND slot_end = ? AND status = 'INVITED'
           ORDER BY updated_at DESC LIMIT 1`
        )
        .get(updatedBooking.event_type_id, updatedBooking.start_time, updatedBooking.end_time) as
        | ({ id: string; email: string } & Record<string, unknown>)
        | undefined;
      if (invited) {
        invitedWaitlistEntry = invited;
        waitlistActionToken = signActionToken({
          purpose: 'WAITLIST',
          resourceId: invited.id,
          actorRole: 'WAITLIST',
          actorEmail: invited.email,
        });
      }
    }

    res.json({
      ...outcome,
      commitment: updatedCommitment,
      booking: updatedBooking,
      invitedWaitlistEntry,
      waitlistActionToken,
    });
  }));

  // Waitlist endpoints
  const joinWaitlistSchema = z.object({
    eventTypeId: z.string().min(1).max(128),
    slotStart: z.string().datetime(),
    slotEnd: z.string().datetime(),
    name: z.string().min(1).max(120),
    email: z.string().email().max(254),
    priorityTier: z.enum(['STANDARD', 'VIP', 'URGENT']).optional(),
  });

  app.post('/api/waitlist', (req: AuthRequest, res) => {
    const parsed = joinWaitlistSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid waitlist payload', details: parsed.error.flatten() });
      return;
    }
    const entry = joinWaitlist({
      eventTypeIdOrSlug: parsed.data.eventTypeId,
      slotStart: parsed.data.slotStart,
      slotEnd: parsed.data.slotEnd,
      name: parsed.data.name,
      email: parsed.data.email,
      priorityTier: parsed.data.priorityTier,
      userId: req.authUser?.id || null,
    });
    const waitlistActionToken = signActionToken({
      purpose: 'WAITLIST',
      resourceId: entry.id as string,
      actorRole: 'WAITLIST',
      actorEmail: String(entry.email),
    });
    res.status(201).json({ entry, waitlistActionToken });
  });

  app.get('/api/waitlist', (req: AuthRequest, res) => {
    const db = getDb();
    const eventTypeId = req.query.eventTypeId ? String(req.query.eventTypeId) : null;
    const slotStart = req.query.slotStart ? String(req.query.slotStart) : null;

    let sql = `
      SELECT w.*, et.team_name, et.title as event_title, et.slug as event_slug
      FROM waitlist_entries w
      JOIN event_types et ON w.event_type_id = et.id
      WHERE 1=1
    `;
    const params: SQLInputValue[] = [];
    if (eventTypeId) {
      sql += ' AND (w.event_type_id = ? OR et.slug = ?)';
      params.push(eventTypeId, eventTypeId);
    }
    if (slotStart) {
      sql += ' AND w.slot_start = ?';
      params.push(slotStart);
    }
    if (req.authUser && req.authUser.role !== 'ADMIN') {
      sql += ' AND (LOWER(w.email) = ? OR et.owner_id = ?)';
      params.push(req.authUser.email.toLowerCase(), req.authUser.id);
    } else if (!req.authUser && !eventTypeId) {
      res.status(401).json({ error: 'Authentication or eventTypeId scope required.' });
      return;
    }

    sql += ' ORDER BY w.created_at DESC LIMIT 100';
    const entries = db.prepare(sql).all(...params);
    res.json({ entries });
  });

  function authorizeWaitlistActor(req: AuthRequest, entryId: string): { email: string; uid: string | null } {
    const db = getDb();
    const entry = db.prepare('SELECT * FROM waitlist_entries WHERE id = ?').get(entryId) as
      | { id: string; email: string }
      | undefined;
    if (!entry) {
      throw new DomainError(404, 'WAITLIST_ENTRY_NOT_FOUND', 'Waitlist entry not found.');
    }

    const rawToken = getActionTokenFromReq(req);
    if (rawToken) {
      const parsed = verifyActionToken(rawToken);
      if (parsed) {
        if (parsed.purpose === 'WAITLIST' && parsed.resourceId === entryId) {
          return { email: parsed.actorEmail, uid: null };
        }
        if (!req.authUser) {
          throw new DomainError(403, 'FORBIDDEN', 'Action token is not authorized for this waitlist entry.');
        }
      }
    }

    if (!req.authUser) {
      throw new DomainError(401, 'UNAUTHORIZED', 'Authentication or waitlist action token required.');
    }
    if (
      req.authUser.email.toLowerCase() !== entry.email.toLowerCase() &&
      req.authUser.role !== 'ADMIN'
    ) {
      throw new DomainError(403, 'FORBIDDEN', 'Only the invited waitlisted attendee can respond.');
    }
    return { email: entry.email, uid: req.authUser.uid };
  }

  app.post('/api/waitlist/:id/accept', asyncHandler(async (req: AuthRequest, res) => {
    const actor = authorizeWaitlistActor(req, req.params.id);
    const result = await acceptWaitlistInvitation({
      waitlistEntryId: req.params.id,
      actorEmail: actor.email,
      actorUid: actor.uid,
    });
    res.json(result);
  }));

  app.post('/api/waitlist/:id/decline', (req: AuthRequest, res) => {
    const actor = authorizeWaitlistActor(req, req.params.id);
    const result = declineOrExpireWaitlistInvitation({
      waitlistEntryId: req.params.id,
      mode: 'DECLINED',
      actorEmail: actor.email,
      actorUid: actor.uid,
    });
    res.json(result);
  });

  app.delete('/api/waitlist/:id/leave', (req: AuthRequest, res) => {
    const actor = authorizeWaitlistActor(req, req.params.id);
    const db = getDb();
    const now = new Date().toISOString();
    const upd = db
      .prepare(`UPDATE waitlist_entries SET status = 'LEFT', responded_at = ?, updated_at = ? WHERE id = ? AND status = 'WAITING'`)
      .run(now, now, req.params.id);
    if (upd.changes === 0) {
      res.status(409).json({ error: 'Waitlist entry is not in WAITING status.' });
      return;
    }
    writeAuditLog(actor.uid, actor.email, 'WAITLIST_LEFT', 'waitlist', req.params.id, {});
    res.json({ status: 'LEFT', id: req.params.id });
  });

  app.post('/api/waitlist/process-expired', requireAuth, asyncHandler(async (_req, res) => {
    const db = getDb();
    const nowIso = new Date().toISOString();
    const expired = db
      .prepare(`SELECT id FROM waitlist_entries WHERE status = 'INVITED' AND invitation_expires_at <= ?`)
      .all(nowIso) as Array<{ id: string }>;

    const processed: string[] = [];
    for (const row of expired) {
      declineOrExpireWaitlistInvitation({
        waitlistEntryId: row.id,
        mode: 'EXPIRED',
        actorEmail: 'system@kal.com',
      });
      processed.push(row.id);
    }
    await processDueJobs();
    res.json({ processedCount: processed.length, processedIds: processed });
  }));

  // Notifications
  app.get('/api/notifications', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const email = req.authUser!.email.toLowerCase();
    const rows =
      req.authUser!.role === 'ADMIN'
        ? db.prepare('SELECT * FROM notifications ORDER BY created_at DESC LIMIT 50').all()
        : db.prepare('SELECT * FROM notifications WHERE LOWER(recipient_email) = ? ORDER BY created_at DESC LIMIT 50').all(email);
    res.json({ notifications: rows });
  });

  app.patch('/api/notifications/:id/read', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const row = db.prepare('SELECT * FROM notifications WHERE id = ?').get(req.params.id) as
      | { id: string; recipient_email: string }
      | undefined;
    if (!row) {
      res.status(404).json({ error: 'Notification not found' });
      return;
    }
    if (req.authUser!.role !== 'ADMIN' && row.recipient_email.toLowerCase() !== req.authUser!.email.toLowerCase()) {
      res.status(403).json({ error: 'Forbidden' });
      return;
    }
    db.prepare('UPDATE notifications SET is_read = 1 WHERE id = ?').run(row.id);
    res.json({ id: row.id, isRead: true });
  });

  // Fetch.ai Meeting Intelligence APIs
  const transcriptSchema = z.object({
    bookingId: z.string().min(1).max(128),
    sourceType: z.enum(['TRANSCRIPT', 'NOTES']),
    content: z.string().min(10).max(50000),
  });

  app.post('/api/intelligence/transcripts', (req: AuthRequest, res) => {
    const parsed = transcriptSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid transcript/notes payload', details: parsed.error.flatten() });
      return;
    }
    const actor = authorizeBookingActor(req, parsed.data.bookingId);
    const db = getDb();
    const id = newId('tr');
    const now = new Date().toISOString();
    db.prepare(
      `INSERT INTO meeting_transcripts (id, booking_id, author_id, author_email, source_type, content, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?)`
    ).run(id, parsed.data.bookingId, req.authUser?.id || null, actor.actorEmail, parsed.data.sourceType, parsed.data.content.trim(), now);

    writeAuditLog(actor.actorUid, actor.actorEmail, 'TRANSCRIPT_SUBMITTED', 'booking', parsed.data.bookingId, {
      transcriptId: id,
      sourceType: parsed.data.sourceType,
    });

    res.status(201).json({ transcript: db.prepare('SELECT * FROM meeting_transcripts WHERE id = ?').get(id) });
  });

  app.get('/api/intelligence/summaries', (req: AuthRequest, res) => {
    const db = getDb();

    // Collect booking IDs authorized via signed X-Action-Token / X-Action-Tokens headers
    const authorizedBookingIds = new Set<string>();
    const tokenListRaw = [
      ...(typeof req.headers['x-action-token'] === 'string' ? [req.headers['x-action-token']] : []),
      ...(typeof req.headers['x-action-tokens'] === 'string' ? req.headers['x-action-tokens'].split(',') : []),
    ]
      .map((s) => s.trim())
      .filter(Boolean)
      .slice(0, 50);

    for (const raw of tokenListRaw) {
      const parsed = verifyActionToken(raw);
      if (!parsed) continue;
      if (parsed.purpose === 'BOOKING_ACCESS') {
        authorizedBookingIds.add(parsed.resourceId);
      } else if (parsed.purpose === 'COMMITMENT') {
        const c = db.prepare('SELECT booking_id FROM commitments WHERE id = ?').get(parsed.resourceId) as
          | { booking_id: string }
          | undefined;
        if (c?.booking_id) authorizedBookingIds.add(c.booking_id);
      }
    }

    if (!req.authUser && authorizedBookingIds.size === 0) {
      res.json({ summaries: [], actionItemsBySummary: {} });
      return;
    }

    const whereParts: string[] = [];
    const params: SQLInputValue[] = [];

    if (req.authUser) {
      if (req.authUser.role === 'ADMIN') {
        whereParts.push('1=1');
      } else {
        const email = req.authUser.email.toLowerCase();
        whereParts.push('(LOWER(b.attendee_email) = ? OR LOWER(h.email) = ?)');
        params.push(email, email);
      }
    }

    if (authorizedBookingIds.size > 0) {
      const ids = Array.from(authorizedBookingIds);
      const placeholders = ids.map(() => '?').join(', ');
      whereParts.push(`b.id IN (${placeholders})`);
      params.push(...ids);
    }

    const sql = `
      SELECT s.*,
             b.title as booking_title, b.start_time, b.end_time, b.status as booking_status,
             b.attendee_name, b.attendee_email, b.event_type_id,
             h.name as host_name, h.email as host_email,
             et.team_name, et.slug as event_slug
      FROM meeting_summaries s
      JOIN bookings b ON s.booking_id = b.id
      JOIN users h ON b.host_id = h.id
      JOIN event_types et ON b.event_type_id = et.id
      WHERE (${whereParts.join(' OR ')})
      ORDER BY s.created_at DESC
      LIMIT 100
    `;

    const summaries = db.prepare(sql).all(...params) as Array<{ id: string } & Record<string, unknown>>;
    const actionItemsBySummary: Record<string, unknown[]> = {};
    if (summaries.length > 0) {
      const sumPlaceholders = summaries.map(() => '?').join(', ');
      const items = db
        .prepare(`SELECT * FROM action_items WHERE summary_id IN (${sumPlaceholders}) ORDER BY created_at ASC`)
        .all(...summaries.map((s) => s.id)) as Array<{ summary_id: string } & Record<string, unknown>>;
      for (const item of items) {
        if (!actionItemsBySummary[item.summary_id]) {
          actionItemsBySummary[item.summary_id] = [];
        }
        actionItemsBySummary[item.summary_id].push(item);
      }
    }

    res.json({ summaries, actionItemsBySummary });
  });

  const generateSummarySchema = z.object({
    bookingId: z.string().min(1).max(128),
    transcriptId: z.string().min(1).max(128).optional(),
    sourceType: z.enum(['TRANSCRIPT', 'NOTES']).optional(),
    content: z.string().min(10).max(50000).optional(),
  });

  app.post('/api/intelligence/summaries', asyncHandler(async (req: AuthRequest, res) => {
    const parsed = generateSummarySchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid summary request', details: parsed.error.flatten() });
      return;
    }

    const actor = authorizeBookingActor(req, parsed.data.bookingId);
    const db = getDb();
    const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(parsed.data.bookingId) as unknown as BookingRow;
    const host = db.prepare('SELECT email FROM users WHERE id = ?').get(booking.host_id) as { email: string };

    let transcriptRow = parsed.data.transcriptId
      ? (db.prepare('SELECT * FROM meeting_transcripts WHERE id = ? AND booking_id = ?').get(
          parsed.data.transcriptId,
          booking.id
        ) as { id: string; source_type: 'TRANSCRIPT' | 'NOTES'; content: string } | undefined)
      : (db
          .prepare('SELECT * FROM meeting_transcripts WHERE booking_id = ? ORDER BY created_at DESC LIMIT 1')
          .get(booking.id) as { id: string; source_type: 'TRANSCRIPT' | 'NOTES'; content: string } | undefined);

    if (!transcriptRow && parsed.data.content) {
      const tid = newId('tr');
      const now = new Date().toISOString();
      const sType = parsed.data.sourceType || 'NOTES';
      db.prepare(
        `INSERT INTO meeting_transcripts (id, booking_id, author_id, author_email, source_type, content, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`
      ).run(tid, booking.id, req.authUser?.id || null, actor.actorEmail, sType, parsed.data.content.trim(), now);
      transcriptRow = { id: tid, source_type: sType, content: parsed.data.content.trim() };
    } else if (!transcriptRow && booking.notes && booking.notes.trim().length >= 10) {
      // Notes-based fallback when transcript integration is unavailable
      const tid = newId('tr');
      const now = new Date().toISOString();
      db.prepare(
        `INSERT INTO meeting_transcripts (id, booking_id, author_id, author_email, source_type, content, created_at)
         VALUES (?, ?, ?, ?, 'NOTES', ?, ?)`
      ).run(tid, booking.id, req.authUser?.id || null, actor.actorEmail, booking.notes.trim(), now);
      transcriptRow = { id: tid, source_type: 'NOTES', content: booking.notes.trim() };
    }

    if (!transcriptRow) {
      res.status(400).json({
        error: 'No transcript or meeting notes available for this booking. Submit transcript or notes first.',
      });
      return;
    }

    const aiSummary = await runMeetingIntelligencePipeline({
      bookingId: booking.id,
      content: transcriptRow.content,
      sourceType: transcriptRow.source_type,
      meeting: {
        title: booking.title,
        hostEmail: host.email,
        attendeeEmail: booking.attendee_email,
      },
    });

    const summaryId = newId('sum');
    const now = new Date().toISOString();
    const suggestedBooking = aiSummary.suggestedFollowupTitle
      ? {
          title: aiSummary.suggestedFollowupTitle,
          recommendedDaysFromNow: aiSummary.suggestedFollowupDays || 7,
          eventTypeId: booking.event_type_id,
        }
      : null;

    db.prepare(
      `INSERT INTO meeting_summaries (
        id, booking_id, transcript_id, overview, discussion_points_json, decisions_json,
        follow_up_recommendations_json, suggested_followup_booking_json, model_used, agent_run_id, grounding_source, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    ).run(
      summaryId,
      booking.id,
      transcriptRow.id,
      aiSummary.overview,
      JSON.stringify(aiSummary.discussionPoints),
      JSON.stringify(aiSummary.decisions),
      JSON.stringify(aiSummary.followUpRecommendations),
      suggestedBooking ? JSON.stringify(suggestedBooking) : null,
      aiSummary.modelUsed,
      aiSummary.agentAddress,
      transcriptRow.source_type,
      now
    );

    const insertItem = db.prepare(
      `INSERT INTO action_items (id, booking_id, summary_id, description, responsible_person, deadline, priority, status, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'PENDING', ?, ?)`
    );
    for (const item of aiSummary.actionItems) {
      insertItem.run(
        newId('act'),
        booking.id,
        summaryId,
        item.description,
        item.responsiblePerson,
        item.deadline,
        item.priority,
        now,
        now
      );
    }

    writeAuditLog(actor.actorUid, actor.actorEmail, 'AI_SUMMARY_GENERATED', 'summary', summaryId, {
      bookingId: booking.id,
      modelUsed: aiSummary.modelUsed,
      groundingSource: transcriptRow.source_type,
    });

    const savedSummary = db.prepare('SELECT * FROM meeting_summaries WHERE id = ?').get(summaryId);
    const savedItems = db.prepare('SELECT * FROM action_items WHERE summary_id = ?').all(summaryId);

    broadcastRealtimeEvent('intelligence:summary_ready', summaryId, {
      bookingId: booking.id,
      summaryId,
    });

    res.status(201).json({ summary: savedSummary, actionItems: savedItems });
  }));

  app.get('/api/intelligence/bookings/:bookingId', (req: AuthRequest, res) => {
    authorizeBookingActor(req, req.params.bookingId);
    const db = getDb();
    const transcripts = db
      .prepare('SELECT * FROM meeting_transcripts WHERE booking_id = ? ORDER BY created_at DESC')
      .all(req.params.bookingId);
    const summaries = db
      .prepare('SELECT * FROM meeting_summaries WHERE booking_id = ? ORDER BY created_at DESC')
      .all(req.params.bookingId);
    const actionItems = db
      .prepare('SELECT * FROM action_items WHERE booking_id = ? ORDER BY created_at ASC')
      .all(req.params.bookingId);
    const agentLogs = db
      .prepare('SELECT * FROM agent_execution_logs WHERE booking_id = ? ORDER BY created_at DESC LIMIT 20')
      .all(req.params.bookingId);

    res.json({ transcripts, summaries, actionItems, agentLogs });
  });

  const updateActionItemSchema = z.object({
    status: z.enum(['PENDING', 'IN_PROGRESS', 'COMPLETED']).optional(),
    priority: z.enum(['LOW', 'MEDIUM', 'HIGH']).optional(),
  });

  app.patch('/api/intelligence/action-items/:id', (req: AuthRequest, res) => {
    const parsed = updateActionItemSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid action item update', details: parsed.error.flatten() });
      return;
    }
    const db = getDb();
    const item = db.prepare('SELECT * FROM action_items WHERE id = ?').get(req.params.id) as
      | { id: string; booking_id: string; status: string; priority: string }
      | undefined;
    if (!item) {
      res.status(404).json({ error: 'Action item not found' });
      return;
    }
    authorizeBookingActor(req, item.booking_id);
    const now = new Date().toISOString();
    db.prepare('UPDATE action_items SET status = ?, priority = ?, updated_at = ? WHERE id = ?').run(
      parsed.data.status ?? item.status,
      parsed.data.priority ?? item.priority,
      now,
      item.id
    );
    res.json({ actionItem: db.prepare('SELECT * FROM action_items WHERE id = ?').get(item.id) });
  });

  const followUpSchema = z.object({
    bookingId: z.string().min(1).max(128),
    reminderRunAt: z.string().datetime().optional(),
    message: z.string().min(3).max(500),
  });

  app.post('/api/intelligence/follow-ups', (req: AuthRequest, res) => {
    const parsed = followUpSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid follow-up payload', details: parsed.error.flatten() });
      return;
    }
    const actor = authorizeBookingActor(req, parsed.data.bookingId);
    const runAt = parsed.data.reminderRunAt || new Date(Date.now() + 24 * 3600_000).toISOString();
    scheduleJob({
      jobType: 'FOLLOWUP_REMINDER',
      idempotencyKey: `followup:${parsed.data.bookingId}:${Date.now()}`,
      targetId: parsed.data.bookingId,
      runAt,
      payload: {
        bookingId: parsed.data.bookingId,
        recipientEmail: actor.actorEmail,
        message: parsed.data.message,
      },
    });
    createNotification({
      recipientEmail: actor.actorEmail,
      bookingId: parsed.data.bookingId,
      type: 'FOLLOWUP_SCHEDULED',
      title: 'Follow-up Reminder Scheduled',
      message: `Scheduled for ${runAt}: ${parsed.data.message}`,
    });
    res.status(201).json({ scheduledAt: runAt, message: parsed.data.message });
  });

  // Signed webhook verification endpoint for calendar events
  app.post('/api/webhooks/calendar', (req, res) => {
    if (!config.calendarWebhookSecret) {
      res.status(503).json({ error: 'Calendar webhook secret is not configured.' });
      return;
    }
    const sig = req.headers['x-kal-calendar-signature'] as string | undefined;
    const raw = JSON.stringify(req.body || {});
    if (!verifyWebhookSignature(raw, sig, config.calendarWebhookSecret)) {
      res.status(401).json({ error: 'Invalid webhook signature' });
      return;
    }
    res.json({ received: true });
  });

  // Cal.com Webhook Subscriptions (SSRF-validated)
  app.get('/api/webhooks', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const rows =
      req.authUser!.role === 'ADMIN'
        ? db
            .prepare(
              'SELECT id, user_id, event_type_id, subscriber_url, event_triggers_json, active, created_at FROM webhooks ORDER BY created_at DESC LIMIT 50'
            )
            .all()
        : db
            .prepare(
              'SELECT id, user_id, event_type_id, subscriber_url, event_triggers_json, active, created_at FROM webhooks WHERE user_id = ? ORDER BY created_at DESC LIMIT 50'
            )
            .all(req.authUser!.id);
    res.json({ webhooks: rows });
  });

  const createWebhookSchema = z.object({
    subscriberUrl: z.string().url().max(512),
    eventTypeId: z.string().min(1).max(128).optional().nullable(),
    eventTriggers: z
      .array(
        z.enum([
          'BOOKING_CREATED',
          'BOOKING_RESCHEDULED',
          'BOOKING_CANCELLED',
          'COMMITMENT_CONFIRMED',
          'WAITLIST_RECOVERED',
        ])
      )
      .min(1),
  });

  app.post('/api/webhooks', requireAuth, (req: AuthRequest, res) => {
    const parsed = createWebhookSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'Invalid webhook payload', details: parsed.error.flatten() });
      return;
    }
    const webhook = createWebhookSubscription({
      userId: req.authUser!.id,
      actorUid: req.authUser!.uid,
      actorEmail: req.authUser!.email,
      eventTypeId: parsed.data.eventTypeId || null,
      subscriberUrl: parsed.data.subscriberUrl,
      eventTriggers: parsed.data.eventTriggers,
    });
    res.status(201).json({ webhook });
  });

  app.delete('/api/webhooks/:id', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const row = db.prepare('SELECT id, user_id FROM webhooks WHERE id = ?').get(req.params.id) as
      | { id: string; user_id: string }
      | undefined;
    if (!row) {
      res.status(404).json({ error: 'Webhook not found' });
      return;
    }
    if (req.authUser!.role !== 'ADMIN' && row.user_id !== req.authUser!.id) {
      res.status(403).json({ error: 'Forbidden' });
      return;
    }
    db.prepare('DELETE FROM webhooks WHERE id = ?').run(row.id);
    writeAuditLog(req.authUser!.uid, req.authUser!.email, 'WEBHOOK_DELETED', 'webhook', row.id, {});
    res.json({ deleted: true, id: row.id });
  });

  // Agent execution & audit log inspection (for authenticated user's own resources or Admin)
  app.get('/api/agent-logs', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const logs =
      req.authUser!.role === 'ADMIN'
        ? db.prepare('SELECT * FROM agent_execution_logs ORDER BY created_at DESC LIMIT 30').all()
        : db
            .prepare(
              `SELECT l.* FROM agent_execution_logs l
               LEFT JOIN bookings b ON l.booking_id = b.id
               LEFT JOIN users h ON b.host_id = h.id
               WHERE LOWER(b.attendee_email) = ? OR LOWER(h.email) = ?
               ORDER BY l.created_at DESC LIMIT 30`
            )
            .all(req.authUser!.email.toLowerCase(), req.authUser!.email.toLowerCase());
    res.json({ logs });
  });

  app.get('/api/audit-logs', requireAuth, (req: AuthRequest, res) => {
    const db = getDb();
    const logs =
      req.authUser!.role === 'ADMIN'
        ? db.prepare('SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT 40').all()
        : db
            .prepare('SELECT * FROM audit_logs WHERE LOWER(actor_email) = ? ORDER BY created_at DESC LIMIT 40')
            .all(req.authUser!.email.toLowerCase());
    res.json({ logs });
  });

  // Explicit JSON 404 for unmatched /api routes
  app.use('/api', (_req: Request, res: Response) => {
    res.status(404).json({ error: 'API route not found', code: 'NOT_FOUND' });
  });

  // Centralized error handler
  app.use((err: unknown, _req: Request, res: Response, _next: express.NextFunction) => {
    if (err instanceof DomainError) {
      res.status(err.statusCode).json({ error: err.message, code: err.code });
      return;
    }
    if (err instanceof AIServiceUnavailableError) {
      res.status(503).json({ error: err.message, code: 'AI_SERVICE_UNAVAILABLE' });
      return;
    }
    console.error('[api-error]', err);
    res.status(500).json({ error: 'Internal server error' });
  });

  return app;
}

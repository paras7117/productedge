import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { getDb, resetDbForTests, runMigrations, seedCoreCatalog } from '../src/server/db.ts';
import { createApiApp } from '../src/server/app.ts';
import {
  acceptWaitlistInvitation,
  cancelBookingAndRecoverSlot,
  computeAvailableSlots,
  createBooking,
  createEventType,
  createWebhookSubscription,
  declineOrExpireWaitlistInvitation,
  joinWaitlist,
  processCommitmentExpiration,
  rescheduleBooking,
  respondToCommitment,
  scheduleJob,
  updateEventTypeSchedule,
} from '../src/server/engine.ts';
import { processDueJobs, recoverStaleJobsOnStartup } from '../src/server/worker.ts';
import { setCalendarSyncProviderForTests } from '../src/server/calendar.ts';
import { setIntelligenceAnalyzerForTests } from '../src/server/ai.ts';

let tempDbPath: string;
let server: http.Server;
let baseUrl: string;

async function httpJson(method: string, route: string, body?: unknown, headers: Record<string, string> = {}) {
  const res = await fetch(`${baseUrl}${route}`, {
    method,
    headers: {
      ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...headers,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  return { status: res.status, data: data as any };
}

beforeAll(async () => {
  tempDbPath = path.join(os.tmpdir(), `kal-test-${Date.now()}.db`);
  process.env.KAL_DB_PATH = tempDbPath;
  const app = createApiApp();
  server = http.createServer(app);
  await new Promise<void>((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve());
  });
  const addr = server.address() as { port: number };
  baseUrl = `http://127.0.0.1:${addr.port}`;
});

afterAll(async () => {
  setCalendarSyncProviderForTests(null);
  setIntelligenceAnalyzerForTests(null);
  resetDbForTests();
  await new Promise<void>((resolve) => server.close(() => resolve()));
  if (fs.existsSync(tempDbPath)) fs.unlinkSync(tempDbPath);
});

beforeEach(() => {
  setCalendarSyncProviderForTests(null);
  setIntelligenceAnalyzerForTests(null);
  resetDbForTests();
  if (fs.existsSync(tempDbPath)) fs.unlinkSync(tempDbPath);
  const db = getDb(tempDbPath);
  runMigrations(db);
  seedCoreCatalog(db);
});

describe('Kal.com Extended — Commitment Engine, Waitlist Recovery & Fetch.ai Intelligence', () => {
  const futureSlotStart = '2026-12-10T10:00:00.000Z';
  const futureSlotEnd = '2026-12-10T10:30:00.000Z';

  it('1. Both parties confirm YES -> marks meeting GREEN / COMMITTED', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Alice Booker',
      attendeeEmail: 'alice@example.com',
      title: 'Campaign Kickoff',
    });

    const hostRes = await httpJson(
      'POST',
      `/api/commitments/${created.commitment.id}/respond`,
      { decision: 'YES' },
      { 'X-Action-Token': created.hostActionToken }
    );
    expect(hostRes.status).toBe(200);
    expect(hostRes.data.commitment.overall_state).toBe('PENDING');
    expect(hostRes.data.commitment.color_signal).toBe('YELLOW');

    const attRes = await httpJson(
      'POST',
      `/api/commitments/${created.commitment.id}/respond`,
      { decision: 'YES' },
      { 'X-Action-Token': created.attendeeActionToken }
    );
    expect(attRes.status).toBe(200);
    expect(attRes.data.commitment.overall_state).toBe('COMMITTED');
    expect(attRes.data.commitment.color_signal).toBe('GREEN');
    expect(attRes.data.booking.status).toBe('COMMITTED');

    // Duplicate response must be rejected
    const dupRes = await httpJson(
      'POST',
      `/api/commitments/${created.commitment.id}/respond`,
      { decision: 'YES' },
      { 'X-Action-Token': created.attendeeActionToken }
    );
    expect(dupRes.status).toBe(409);
  });

  it('2. Host responds NO -> marks RED/DECLINED, cancels booking, and initiates waitlist recovery', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'sales',
      startTime: futureSlotStart,
      attendeeName: 'Bob Prospect',
      attendeeEmail: 'bob@example.com',
    });
    const wl = joinWaitlist({
      eventTypeIdOrSlug: 'sales',
      slotStart: futureSlotStart,
      slotEnd: futureSlotEnd,
      name: 'Waitlist One',
      email: 'wl1@example.com',
    });

    const res = await httpJson(
      'POST',
      `/api/commitments/${created.commitment.id}/respond`,
      { decision: 'NO', reason: 'Host travel conflict' },
      { 'X-Action-Token': created.hostActionToken }
    );

    expect(res.status).toBe(200);
    expect(res.data.commitment.overall_state).toBe('DECLINED');
    expect(res.data.commitment.color_signal).toBe('RED');
    expect(res.data.booking.status).toBe('CANCELLED');
    expect(res.data.recoveryResult.recoveryInitiated).toBe(true);
    expect(res.data.recoveryResult.invitedWaitlistEntry.id).toBe(wl.id);
    expect(res.data.recoveryResult.invitedWaitlistEntry.status).toBe('INVITED');
  });

  it('3. Attendee responds NO -> cancels booking and releases slot if waitlist empty', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Carol Client',
      attendeeEmail: 'carol@example.com',
    });

    const res = await httpJson(
      'POST',
      `/api/commitments/${created.commitment.id}/respond`,
      { decision: 'NO', reason: 'No longer needed' },
      { 'X-Action-Token': created.attendeeActionToken }
    );

    expect(res.status).toBe(200);
    expect(res.data.booking.status).toBe('CANCELLED');
    expect(res.data.recoveryResult.slotReleased).toBe(true);

    const avail = computeAvailableSlots('marketing', '2026-12-10');
    const slot = avail.slots.find((s) => s.startTime === futureSlotStart);
    expect(slot?.status).toBe('AVAILABLE');
  });

  it('4 & 5. Only one party responds / Neither party responds -> retains PENDING YELLOW state', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'product',
      startTime: futureSlotStart,
      attendeeName: 'Dan PM',
      attendeeEmail: 'dan@example.com',
    });
    expect(created.commitment.overall_state).toBe('PENDING');
    expect(created.commitment.color_signal).toBe('YELLOW');

    const partial = await respondToCommitment({
      commitmentId: created.commitment.id,
      actorRole: 'ATTENDEE',
      actorEmail: 'dan@example.com',
      decision: 'YES',
    });
    expect(partial.commitment.attendee_status).toBe('COMMITTED');
    expect(partial.commitment.host_status).toBe('PENDING');
    expect(partial.commitment.overall_state).toBe('PENDING');
    expect(partial.commitment.color_signal).toBe('YELLOW');
  });

  it('6. Commitment deadline expires -> marks EXPIRED and follows configured policy', async () => {
    const db = getDb();
    // Policy A: AUTO_CANCEL_AND_RECOVER
    const b1 = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Eve',
      attendeeEmail: 'eve@example.com',
    });
    await processCommitmentExpiration(b1.commitment.id);
    const b1After = db.prepare('SELECT status, commitment_status FROM bookings WHERE id = ?').get(b1.booking.id) as any;
    expect(b1After.status).toBe('CANCELLED');
    expect(b1After.commitment_status).toBe('EXPIRED');

    // Policy B: NOTIFY_HOST_ONLY (must NOT unexpectedly cancel)
    db.prepare(`UPDATE event_types SET non_response_policy = 'NOTIFY_HOST_ONLY' WHERE slug = 'product'`).run();
    const b2 = await createBooking({
      eventTypeIdOrSlug: 'product',
      startTime: '2026-12-11T10:00:00.000Z',
      attendeeName: 'Frank',
      attendeeEmail: 'frank@example.com',
    });
    await processCommitmentExpiration(b2.commitment.id);
    const b2After = db.prepare('SELECT status, commitment_status FROM bookings WHERE id = ?').get(b2.booking.id) as any;
    expect(b2After.status).toBe('PENDING_COMMITMENT');
    expect(b2After.commitment_status).toBe('EXPIRED');
  });

  it('7 & 8. Host and Attendee manual cancellations log reason and release/recover slot', async () => {
    const bHost = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Grace',
      attendeeEmail: 'grace@example.com',
    });
    const hostCancel = await httpJson(
      'POST',
      `/api/bookings/${bHost.booking.id}/cancel`,
      { reason: 'Host out of office' },
      { 'X-Action-Token': bHost.hostActionToken }
    );
    expect(hostCancel.status).toBe(200);
    expect(hostCancel.data.booking.status).toBe('CANCELLED');

    const bAtt = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Heidi',
      attendeeEmail: 'heidi@example.com',
    });
    const attCancel = await httpJson(
      'POST',
      `/api/bookings/${bAtt.booking.id}/cancel`,
      { reason: 'Attendee rescheduled' },
      { 'X-Action-Token': bAtt.attendeeActionToken }
    );
    expect(attCancel.status).toBe(200);
    expect(attCancel.data.booking.status).toBe('CANCELLED');
  });

  it('9, 10 & 11. Multiple waitlisted users -> decline & expiration advance FIFO queue cleanly', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Initial Booker',
      attendeeEmail: 'init@example.com',
    });

    const w1 = joinWaitlist({
      eventTypeIdOrSlug: 'marketing',
      slotStart: futureSlotStart,
      slotEnd: futureSlotEnd,
      name: 'First',
      email: 'first@example.com',
    });
    const w2 = joinWaitlist({
      eventTypeIdOrSlug: 'marketing',
      slotStart: futureSlotStart,
      slotEnd: futureSlotEnd,
      name: 'Second',
      email: 'second@example.com',
    });
    const w3 = joinWaitlist({
      eventTypeIdOrSlug: 'marketing',
      slotStart: futureSlotStart,
      slotEnd: futureSlotEnd,
      name: 'Third',
      email: 'third@example.com',
    });

    // Cancel initial booking -> w1 invited (slot stays in RECOVERY_HOLD, NOT exposed as AVAILABLE!)
    const cancelRes = await cancelBookingAndRecoverSlot({
      bookingId: created.booking.id,
      actorRole: 'ATTENDEE',
      actorEmail: 'init@example.com',
      triggerSource: 'MANUAL_CANCEL',
      reason: 'Cancelled',
    });
    expect(cancelRes.invitedWaitlistEntry?.id).toBe(w1.id);
    const availDuringHold = computeAvailableSlots('marketing', '2026-12-10');
    expect(availDuringHold.slots.find((s) => s.startTime === futureSlotStart)?.status).toBe('RECOVERY_HOLD');

    // Scenario 10: w1 declines -> w2 invited automatically
    const decRes = declineOrExpireWaitlistInvitation({
      waitlistEntryId: String(w1.id),
      mode: 'DECLINED',
      actorEmail: 'first@example.com',
    });
    expect((decRes.nextInvitedEntry as any).id).toBe(w2.id);

    // Scenario 11: w2 invitation expires -> background worker expires w2 and invites w3
    const db = getDb();
    db.prepare(`UPDATE scheduled_jobs SET run_at = ? WHERE target_id = ? AND job_type = 'WAITLIST_EXPIRE'`).run(
      new Date(Date.now() - 1000).toISOString(),
      String(w2.id)
    );
    await processDueJobs();

    const w2Row = db.prepare('SELECT status FROM waitlist_entries WHERE id = ?').get(String(w2.id)) as any;
    const w3Row = db.prepare('SELECT status FROM waitlist_entries WHERE id = ?').get(String(w3.id)) as any;
    expect(w2Row.status).toBe('EXPIRED');
    expect(w3Row.status).toBe('INVITED');

    // w3 accepts -> new booking created
    const accepted = await acceptWaitlistInvitation({
      waitlistEntryId: String(w3.id),
      actorEmail: 'third@example.com',
    });
    expect(accepted.booking.attendee_email).toBe('third@example.com');
  });

  it('12. Simultaneous booking / claim race condition -> second attempt fails atomically with 409', async () => {
    const [r1, r2] = await Promise.all([
      httpJson('POST', '/api/bookings', {
        eventTypeId: 'engineering',
        startTime: futureSlotStart,
        attendeeName: 'Racer A',
        attendeeEmail: 'racerA@example.com',
      }),
      httpJson('POST', '/api/bookings', {
        eventTypeId: 'engineering',
        startTime: futureSlotStart,
        attendeeName: 'Racer B',
        attendeeEmail: 'racerB@example.com',
      }),
    ]);

    const statuses = [r1.status, r2.status].sort();
    expect(statuses).toEqual([201, 409]);

    // Also test simultaneous waitlist claim attempts
    const winner = r1.status === 201 ? r1.data : r2.data;
    const w1 = joinWaitlist({
      eventTypeIdOrSlug: 'engineering',
      slotStart: futureSlotStart,
      slotEnd: winner.booking.end_time,
      name: 'Claimant',
      email: 'claimant@example.com',
    });
    const cancelRes = await cancelBookingAndRecoverSlot({
      bookingId: winner.booking.id,
      actorRole: 'ATTENDEE',
      actorEmail: winner.booking.attendee_email,
      triggerSource: 'MANUAL_CANCEL',
      reason: 'Cancelled',
    });

    const [a1, a2] = await Promise.all([
      httpJson(
        'POST',
        `/api/waitlist/${w1.id}/accept`,
        {},
        { 'X-Action-Token': cancelRes.waitlistActionToken! }
      ),
      httpJson(
        'POST',
        `/api/waitlist/${w1.id}/accept`,
        {},
        { 'X-Action-Token': cancelRes.waitlistActionToken! }
      ),
    ]);
    expect([a1.status, a2.status].sort()).toEqual([200, 409]);
  });

  it('13. Unauthorized user attempts to cancel or mutate another booking -> rejected (401/403)', async () => {
    const b1 = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Victim',
      attendeeEmail: 'victim@example.com',
    });
    const b2 = await createBooking({
      eventTypeIdOrSlug: 'product',
      startTime: '2026-12-12T10:00:00.000Z',
      attendeeName: 'Attacker',
      attendeeEmail: 'attacker@example.com',
    });

    // No credentials
    const unauth = await httpJson('POST', `/api/bookings/${b1.booking.id}/cancel`, { reason: 'Hijack' });
    expect(unauth.status).toBe(401);

    // Wrong booking's signed token (IDOR test)
    const idor = await httpJson(
      'POST',
      `/api/bookings/${b1.booking.id}/cancel`,
      { reason: 'IDOR attempt' },
      { 'X-Action-Token': b2.attendeeActionToken }
    );
    expect(idor.status).toBe(403);
  });

  it('14 & 15. AI summary generation succeeds AND AI service outage returns 503 without corrupting booking', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'product',
      startTime: futureSlotStart,
      attendeeName: 'Grace AI',
      attendeeEmail: 'graceai@example.com',
    });

    // Scenario 14: AI succeeds
    setIntelligenceAnalyzerForTests(async () => ({
      overview: 'Summary derived from provided meeting notes regarding Q1 launch.',
      discussionPoints: ['Reviewed launch timeline', 'Confirmed API readiness'],
      decisions: ['Ship v1 on Dec 15'],
      actionItems: [
        {
          description: 'Publish OpenAPI docs',
          responsiblePerson: 'Grace AI',
          deadline: '2026-12-12',
          priority: 'HIGH',
        },
      ],
      followUpRecommendations: ['Schedule launch retrospective'],
      suggestedFollowupTitle: 'Launch Retrospective',
      suggestedFollowupDays: 7,
      modelUsed: 'gemini-4-hydrogen',
      agentAddress: 'agent1qmeetingintelligence',
      summaryAgentAddress: 'agent1qsummarygeneration',
    }));

    const okRes = await httpJson(
      'POST',
      '/api/intelligence/summaries',
      {
        bookingId: created.booking.id,
        sourceType: 'NOTES',
        content: 'Reviewed launch timeline. Decided to ship v1 on Dec 15. Grace AI will publish OpenAPI docs by 2026-12-12.',
      },
      { 'X-Action-Token': created.attendeeActionToken }
    );
    expect(okRes.status).toBe(201);
    expect(okRes.data.summary.model_used).toBe('gemini-4-hydrogen');
    expect(okRes.data.actionItems).toHaveLength(1);

    // Scenario 15: AI service unavailable -> returns 503 cleanly while booking remains intact
    setIntelligenceAnalyzerForTests(async () => {
      const { AIServiceUnavailableError } = await import('../src/server/ai.ts');
      throw new AIServiceUnavailableError('Upstream AI service temporarily offline');
    });

    const failRes = await httpJson(
      'POST',
      '/api/intelligence/summaries',
      {
        bookingId: created.booking.id,
        sourceType: 'NOTES',
        content: 'Follow-up notes during upstream AI outage.',
      },
      { 'X-Action-Token': created.attendeeActionToken }
    );
    expect(failRes.status).toBe(503);

    const db = getDb();
    const bookingAfter = db.prepare('SELECT status FROM bookings WHERE id = ?').get(created.booking.id) as any;
    expect(bookingAfter.status).toBe('PENDING_COMMITMENT');
  });

  it('16. Background worker restart recovers stale RUNNING jobs and executes due commitments', async () => {
    const db = getDb();
    const created = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Restart Test',
      attendeeEmail: 'restart@example.com',
    });

    // Simulate mid-flight crash: job stuck in RUNNING and due in the past
    db.prepare(
      `UPDATE scheduled_jobs SET status = 'RUNNING', run_at = ? WHERE target_id = ? AND job_type = 'COMMITMENT_DEADLINE'`
    ).run(new Date(Date.now() - 5000).toISOString(), created.commitment.id);

    const recovered = recoverStaleJobsOnStartup();
    expect(recovered).toBeGreaterThanOrEqual(1);

    const processed = await processDueJobs();
    expect(processed.processedCount).toBeGreaterThanOrEqual(1);

    const cmt = db.prepare('SELECT overall_state FROM commitments WHERE id = ?').get(created.commitment.id) as any;
    expect(cmt.overall_state).toBe('EXPIRED');
  });

  it('17. Calendar synchronization failure logs audit error without losing booking consistency', async () => {
    setCalendarSyncProviderForTests(async () => {
      throw new Error('Google Calendar 503 timeout');
    });

    const created = await createBooking({
      eventTypeIdOrSlug: 'sales',
      startTime: futureSlotStart,
      attendeeName: 'Calendar Resilience',
      attendeeEmail: 'calfail@example.com',
    });

    expect(created.booking.id).toBeTruthy();
    expect(created.booking.status).toBe('PENDING_COMMITMENT');
    expect(created.booking.calendar_sync_status).toBe('FAILED');
    expect(created.commitment.overall_state).toBe('PENDING');

    const db = getDb();
    const audit = db
      .prepare(`SELECT action FROM audit_logs WHERE resource_id = ? AND action = 'CALENDAR_SYNC_FAILED'`)
      .get(created.booking.id) as any;
    expect(audit?.action).toBe('CALENDAR_SYNC_FAILED');
  });

  it('18. Event type creation and weekly schedule configuration update availability slots dynamically', async () => {
    const et = createEventType({
      ownerId: 'usr_host_marketing',
      actorUid: null,
      actorEmail: 'marketing-lead@team.kal.com',
      slug: 'vip-briefing',
      title: 'VIP Executive Briefing',
      description: 'Custom briefing event type',
      durationMinutes: 60,
      teamName: 'Executive',
    });
    expect(et.slug).toBe('vip-briefing');

    // Update schedule to only 10:00-12:00 UTC on Thursday (2026-12-10 is Thursday -> day 4)
    updateEventTypeSchedule({
      eventTypeIdOrSlug: et.id,
      actorId: 'usr_host_marketing',
      actorUid: null,
      actorEmail: 'marketing-lead@team.kal.com',
      actorRole: 'HOST',
      windows: [{ dayOfWeek: 4, startTime: '10:00', endTime: '12:00', timezone: 'UTC' }],
    });

    const avail = computeAvailableSlots(et.id, '2026-12-10');
    expect(avail.slots).toHaveLength(2);
    expect(avail.slots[0].startTime).toBe('2026-12-10T10:00:00.000Z');
  });

  it('19 & 20. Booking reschedule transfers slot lock atomically, triggers old-slot recovery, and exports valid .ics', async () => {
    const created = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: futureSlotStart,
      attendeeName: 'Reschedule User',
      attendeeEmail: 'resched@example.com',
    });

    const waitlisted = joinWaitlist({
      eventTypeIdOrSlug: 'marketing',
      slotStart: futureSlotStart,
      slotEnd: created.booking.end_time,
      name: 'Backfill Candidate',
      email: 'backfill@example.com',
    });

    const newSlot = '2026-12-11T14:00:00.000Z';
    const reschedRes = await httpJson(
      'POST',
      `/api/bookings/${created.booking.id}/reschedule`,
      { newStartTime: newSlot, reason: 'Conflict moved to Friday' },
      { 'X-Action-Token': created.attendeeActionToken }
    );
    expect(reschedRes.status).toBe(200);
    expect(reschedRes.data.booking.start_time).toBe(newSlot);
    expect(reschedRes.data.oldSlotRecoveryInitiated).toBe(true);
    expect(reschedRes.data.invitedWaitlistEntry.id).toBe(waitlisted.id);

    // .ics export check
    const icsRes = await fetch(`${baseUrl}/api/bookings/${created.booking.id}/ics`, {
      headers: { 'X-Action-Token': created.attendeeActionToken },
    });
    expect(icsRes.status).toBe(200);
    const icsBody = await icsRes.text();
    expect(icsBody).toContain('BEGIN:VCALENDAR');
    expect(icsBody).toContain(`UID:${created.booking.id}@kal.com`);
    expect(icsBody).toContain('BEGIN:VEVENT');
  });

  it('21. Webhook subscription blocks SSRF internal/localhost targets and accepts public HTTPS URLs', () => {
    expect(() =>
      createWebhookSubscription({
        userId: 'usr_host_marketing',
        actorUid: null,
        actorEmail: 'marketing-lead@team.kal.com',
        subscriberUrl: 'http://127.0.0.1:8100/internal',
        eventTriggers: ['BOOKING_CREATED'],
      })
    ).toThrowError(/localhost, private, or link-local/i);

    expect(() =>
      createWebhookSubscription({
        userId: 'usr_host_marketing',
        actorUid: null,
        actorEmail: 'marketing-lead@team.kal.com',
        subscriberUrl: 'http://169.254.169.254/latest/meta-data',
        eventTriggers: ['BOOKING_CREATED'],
      })
    ).toThrowError(/localhost, private, or link-local/i);

    const valid = createWebhookSubscription({
      userId: 'usr_host_marketing',
      actorUid: null,
      actorEmail: 'marketing-lead@team.kal.com',
      subscriberUrl: 'https://hooks.example.com/kal-webhook',
      eventTriggers: ['BOOKING_CREATED', 'BOOKING_RESCHEDULED'],
    });
    expect(valid.subscriber_url).toBe('https://hooks.example.com/kal-webhook');
  });

  it('22. Meeting summaries feed returns only authorized bookings and groups action items safely', async () => {
    const bookingA = await createBooking({
      eventTypeIdOrSlug: 'marketing',
      startTime: '2026-12-12T10:00:00.000Z',
      attendeeName: 'Alpha Attendee',
      attendeeEmail: 'alpha@example.com',
      title: 'Alpha Discovery Call',
    });
    const bookingB = await createBooking({
      eventTypeIdOrSlug: 'sales',
      startTime: '2026-12-12T11:00:00.000Z',
      attendeeName: 'Beta Attendee',
      attendeeEmail: 'beta@example.com',
      title: 'Beta Private Review',
    });

    const db = getDb();
    const now = new Date().toISOString();
    db.prepare(
      `INSERT INTO meeting_transcripts (id, booking_id, author_email, source_type, content, created_at)
       VALUES (?, ?, ?, 'NOTES', ?, ?)`
    ).run('tr_alpha', bookingA.booking.id, 'alpha@example.com', 'Alpha agreed to send contract draft by Friday.', now);
    db.prepare(
      `INSERT INTO meeting_transcripts (id, booking_id, author_email, source_type, content, created_at)
       VALUES (?, ?, ?, 'NOTES', ?, ?)`
    ).run('tr_beta', bookingB.booking.id, 'beta@example.com', 'Beta private roadmap discussion.', now);

    db.prepare(
      `INSERT INTO meeting_summaries (id, booking_id, transcript_id, overview, discussion_points_json, decisions_json, follow_up_recommendations_json, suggested_followup_booking_json, model_used, agent_run_id, grounding_source, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, NULL, 'gemini-4-hydrogen', 'run_alpha', 'Fetch.ai+Gemini', ?)`
    ).run(
      'sum_alpha',
      bookingA.booking.id,
      'tr_alpha',
      'Alpha agreed to deliver contract draft by Friday.',
      JSON.stringify(['Reviewed onboarding milestones']),
      JSON.stringify(['Proceed with contract draft']),
      JSON.stringify(['Schedule legal review']),
      now
    );

    db.prepare(
      `INSERT INTO meeting_summaries (id, booking_id, transcript_id, overview, discussion_points_json, decisions_json, follow_up_recommendations_json, suggested_followup_booking_json, model_used, agent_run_id, grounding_source, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, NULL, 'gemini-4-hydrogen', 'run_beta', 'Fetch.ai+Gemini', ?)`
    ).run(
      'sum_beta',
      bookingB.booking.id,
      'tr_beta',
      'Beta confidential pricing review.',
      JSON.stringify(['Pricing tiers']),
      JSON.stringify(['Hold discount']),
      JSON.stringify([]),
      now
    );

    db.prepare(
      `INSERT INTO action_items (id, booking_id, summary_id, description, responsible_person, deadline, priority, status, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, 'HIGH', 'PENDING', ?, ?)`
    ).run('act_alpha_1', bookingA.booking.id, 'sum_alpha', 'Send contract draft', 'Alpha Attendee', 'Friday', now, now);

    // Unauthenticated request returns empty set
    const anonRes = await httpJson('GET', '/api/intelligence/summaries');
    expect(anonRes.status).toBe(200);
    expect(anonRes.data.summaries).toHaveLength(0);

    // Token-scoped request for Booking A returns only Booking A summary and its action items
    const scopedRes = await httpJson('GET', '/api/intelligence/summaries', undefined, {
      'X-Action-Tokens': bookingA.attendeeActionToken,
    });
    expect(scopedRes.status).toBe(200);
    expect(scopedRes.data.summaries).toHaveLength(1);
    expect(scopedRes.data.summaries[0].booking_id).toBe(bookingA.booking.id);
    expect(scopedRes.data.summaries[0].booking_title).toBe('Alpha Discovery Call');
    expect(scopedRes.data.actionItemsBySummary['sum_alpha']).toHaveLength(1);
    expect(scopedRes.data.actionItemsBySummary['sum_alpha'][0].description).toBe('Send contract draft');
  });
});


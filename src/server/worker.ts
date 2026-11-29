import { getDb } from './db.ts';
import {
  createNotification,
  declineOrExpireWaitlistInvitation,
  processCommitmentExpiration,
  type BookingRow,
  type CommitmentRow,
} from './engine.ts';

interface ScheduledJobRow {
  id: string;
  job_type: 'COMMITMENT_REMINDER' | 'COMMITMENT_DEADLINE' | 'WAITLIST_EXPIRE' | 'FOLLOWUP_REMINDER';
  idempotency_key: string;
  target_id: string;
  run_at: string;
  status: string;
  attempts: number;
  max_attempts: number;
  payload_json: string;
}

export function recoverStaleJobsOnStartup(): number {
  const db = getDb();
  const nowIso = new Date().toISOString();
  const res = db
    .prepare(`UPDATE scheduled_jobs SET status = 'PENDING', updated_at = ? WHERE status = 'RUNNING'`)
    .run(nowIso);
  return Number(res.changes || 0);
}

export async function processDueJobs(nowOverride?: Date): Promise<{
  processedCount: number;
  failedCount: number;
}> {
  const db = getDb();
  const nowIso = (nowOverride || new Date()).toISOString();

  const dueJobs = db
    .prepare(
      `SELECT * FROM scheduled_jobs
       WHERE status = 'PENDING' AND run_at <= ?
       ORDER BY run_at ASC LIMIT 25`
    )
    .all(nowIso) as unknown as ScheduledJobRow[];

  let processedCount = 0;
  let failedCount = 0;

  for (const job of dueJobs) {
    // Atomic claim prevents duplicate execution across workers
    const claim = db
      .prepare(
        `UPDATE scheduled_jobs SET status = 'RUNNING', attempts = attempts + 1, updated_at = ?
         WHERE id = ? AND status = 'PENDING'`
      )
      .run(nowIso, job.id);

    if (claim.changes !== 1) {
      continue;
    }

    try {
      if (job.job_type === 'COMMITMENT_REMINDER') {
        const commitment = db.prepare('SELECT * FROM commitments WHERE id = ?').get(job.target_id) as
          | CommitmentRow
          | undefined;
        if (commitment && commitment.overall_state === 'PENDING' && !commitment.reminder_sent_at) {
          const booking = db.prepare('SELECT * FROM bookings WHERE id = ?').get(commitment.booking_id) as
            | BookingRow
            | undefined;
          if (booking) {
            const host = db.prepare('SELECT email FROM users WHERE id = ?').get(booking.host_id) as unknown as { email: string };
            if (commitment.host_status === 'PENDING') {
              createNotification({
                userId: booking.host_id,
                recipientEmail: host.email,
                bookingId: booking.id,
                type: 'COMMITMENT_REMINDER',
                title: 'Reminder: Confirm Your Meeting Commitment',
                message: `Deadline approaching (${commitment.deadline_at}) for "${booking.title}". Please confirm YES or release the slot.`,
              });
            }
            if (commitment.attendee_status === 'PENDING') {
              createNotification({
                userId: booking.attendee_id,
                recipientEmail: booking.attendee_email,
                bookingId: booking.id,
                type: 'COMMITMENT_REMINDER',
                title: 'Reminder: Confirm Your Meeting Commitment',
                message: `Deadline approaching (${commitment.deadline_at}) for "${booking.title}". Please confirm YES or release the slot.`,
              });
            }
            db.prepare('UPDATE commitments SET reminder_sent_at = ?, updated_at = ? WHERE id = ?').run(
              nowIso,
              nowIso,
              commitment.id
            );
          }
        }
      } else if (job.job_type === 'COMMITMENT_DEADLINE') {
        await processCommitmentExpiration(job.target_id);
      } else if (job.job_type === 'WAITLIST_EXPIRE') {
        const entry = db.prepare('SELECT status, email FROM waitlist_entries WHERE id = ?').get(job.target_id) as
          | { status: string; email: string }
          | undefined;
        if (entry && entry.status === 'INVITED') {
          declineOrExpireWaitlistInvitation({
            waitlistEntryId: job.target_id,
            mode: 'EXPIRED',
            actorEmail: 'system@kal.com',
          });
        }
      } else if (job.job_type === 'FOLLOWUP_REMINDER') {
        const payload = JSON.parse(job.payload_json) as {
          recipientEmail?: string;
          bookingId?: string;
          message?: string;
        };
        if (payload.recipientEmail && payload.message) {
          createNotification({
            recipientEmail: payload.recipientEmail,
            bookingId: payload.bookingId || null,
            type: 'FOLLOWUP_REMINDER',
            title: 'Post-Meeting Follow-up Reminder',
            message: payload.message,
          });
        }
      }

      db.prepare(`UPDATE scheduled_jobs SET status = 'COMPLETED', updated_at = ? WHERE id = ?`).run(
        new Date().toISOString(),
        job.id
      );
      processedCount++;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      const nextAttempts = job.attempts + 1;
      const nextStatus = nextAttempts >= job.max_attempts ? 'FAILED' : 'PENDING';
      const backoffMs = Math.min(60_000, 2000 * Math.pow(2, nextAttempts));
      const retryRunAt = new Date(Date.now() + backoffMs).toISOString();

      db.prepare(
        `UPDATE scheduled_jobs SET status = ?, run_at = ?, last_error = ?, updated_at = ? WHERE id = ?`
      ).run(nextStatus, retryRunAt, msg.slice(0, 500), new Date().toISOString(), job.id);
      failedCount++;
    }
  }

  return { processedCount, failedCount };
}

let workerTimer: NodeJS.Timeout | null = null;
let isTickRunning = false;

export function startBackgroundWorker(intervalMs = 2000): void {
  if (workerTimer) return;
  recoverStaleJobsOnStartup();
  workerTimer = setInterval(async () => {
    if (isTickRunning) return;
    isTickRunning = true;
    try {
      await processDueJobs();
    } catch (err) {
      console.error('[worker] Error processing due jobs:', err);
    } finally {
      isTickRunning = false;
    }
  }, intervalMs);
}

export function stopBackgroundWorker(): void {
  if (workerTimer) {
    clearInterval(workerTimer);
    workerTimer = null;
  }
}

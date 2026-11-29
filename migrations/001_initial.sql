-- Kal.com Extended Relational Schema (SQLite / PostgreSQL compatible DDL)
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS schema_migrations (
  id TEXT PRIMARY KEY,
  applied_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  firebase_uid TEXT UNIQUE,
  email TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'USER' CHECK (role IN ('USER', 'HOST', 'ADMIN')),
  timezone TEXT NOT NULL DEFAULT 'UTC',
  avatar_url TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS event_types (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL CHECK (duration_minutes >= 5 AND duration_minutes <= 480),
  team_name TEXT NOT NULL,
  team_url TEXT NOT NULL,
  member_count INTEGER NOT NULL DEFAULT 1,
  commitment_lead_hours INTEGER NOT NULL DEFAULT 24 CHECK (commitment_lead_hours >= 0 AND commitment_lead_hours <= 720),
  reminder_lead_hours INTEGER NOT NULL DEFAULT 4 CHECK (reminder_lead_hours >= 0 AND reminder_lead_hours <= 168),
  non_response_policy TEXT NOT NULL DEFAULT 'AUTO_CANCEL_AND_RECOVER' CHECK (non_response_policy IN ('AUTO_CANCEL_AND_RECOVER', 'AUTO_CANCEL_NO_RECOVER', 'NOTIFY_HOST_ONLY')),
  waitlist_accept_minutes INTEGER NOT NULL DEFAULT 30 CHECK (waitlist_accept_minutes >= 1 AND waitlist_accept_minutes <= 1440),
  waitlist_priority_mode TEXT NOT NULL DEFAULT 'FIFO' CHECK (waitlist_priority_mode IN ('FIFO', 'PRIORITY_FIRST')),
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS availability (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  event_type_id TEXT REFERENCES event_types(id) ON DELETE CASCADE,
  day_of_week INTEGER NOT NULL CHECK (day_of_week >= 0 AND day_of_week <= 6),
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'UTC',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS bookings (
  id TEXT PRIMARY KEY,
  event_type_id TEXT NOT NULL REFERENCES event_types(id) ON DELETE CASCADE,
  host_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  attendee_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  attendee_name TEXT NOT NULL,
  attendee_email TEXT NOT NULL,
  title TEXT NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'UTC',
  status TEXT NOT NULL DEFAULT 'PENDING_COMMITMENT' CHECK (status IN ('CONFIRMED', 'PENDING_COMMITMENT', 'COMMITTED', 'CANCELLED', 'COMPLETED', 'EXPIRED')),
  commitment_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (commitment_status IN ('PENDING', 'COMMITTED', 'DECLINED', 'EXPIRED', 'CANCELLED')),
  commitment_deadline TEXT NOT NULL,
  calendar_sync_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (calendar_sync_status IN ('PENDING', 'SYNCED', 'FAILED', 'CANCELLED')),
  calendar_event_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_bookings_host_time ON bookings(host_id, start_time, end_time);
CREATE INDEX IF NOT EXISTS idx_bookings_attendee_email ON bookings(attendee_email);
CREATE INDEX IF NOT EXISTS idx_bookings_event_type ON bookings(event_type_id);

CREATE TABLE IF NOT EXISTS slot_locks (
  id TEXT PRIMARY KEY,
  host_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  slot_start TEXT NOT NULL,
  slot_end TEXT NOT NULL,
  booking_id TEXT REFERENCES bookings(id) ON DELETE SET NULL,
  locked_by_email TEXT NOT NULL,
  lock_status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (lock_status IN ('ACTIVE', 'RELEASED')),
  expires_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uniq_active_slot_lock
  ON slot_locks(host_id, slot_start, slot_end)
  WHERE lock_status = 'ACTIVE';

CREATE TABLE IF NOT EXISTS commitments (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL UNIQUE REFERENCES bookings(id) ON DELETE CASCADE,
  host_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (host_status IN ('PENDING', 'COMMITTED', 'DECLINED', 'EXPIRED', 'CANCELLED')),
  attendee_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (attendee_status IN ('PENDING', 'COMMITTED', 'DECLINED', 'EXPIRED', 'CANCELLED')),
  overall_state TEXT NOT NULL DEFAULT 'PENDING' CHECK (overall_state IN ('PENDING', 'COMMITTED', 'DECLINED', 'EXPIRED', 'CANCELLED')),
  color_signal TEXT NOT NULL DEFAULT 'YELLOW' CHECK (color_signal IN ('YELLOW', 'GREEN', 'RED')),
  deadline_at TEXT NOT NULL,
  reminder_sent_at TEXT,
  non_response_policy TEXT NOT NULL DEFAULT 'AUTO_CANCEL_AND_RECOVER' CHECK (non_response_policy IN ('AUTO_CANCEL_AND_RECOVER', 'AUTO_CANCEL_NO_RECOVER', 'NOTIFY_HOST_ONLY')),
  host_responded_at TEXT,
  attendee_responded_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS commitment_responses (
  id TEXT PRIMARY KEY,
  commitment_id TEXT NOT NULL REFERENCES commitments(id) ON DELETE CASCADE,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  actor_role TEXT NOT NULL CHECK (actor_role IN ('HOST', 'ATTENDEE')),
  actor_email TEXT NOT NULL,
  decision TEXT NOT NULL CHECK (decision IN ('YES', 'NO')),
  reason TEXT,
  responded_at TEXT NOT NULL,
  UNIQUE(commitment_id, actor_role)
);

CREATE TABLE IF NOT EXISTS waitlist_entries (
  id TEXT PRIMARY KEY,
  event_type_id TEXT NOT NULL REFERENCES event_types(id) ON DELETE CASCADE,
  slot_start TEXT NOT NULL,
  slot_end TEXT NOT NULL,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  email TEXT NOT NULL,
  name TEXT NOT NULL,
  priority_score INTEGER NOT NULL DEFAULT 0,
  priority_tier TEXT NOT NULL DEFAULT 'STANDARD' CHECK (priority_tier IN ('STANDARD', 'VIP', 'URGENT')),
  position INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'WAITING' CHECK (status IN ('WAITING', 'INVITED', 'ACCEPTED', 'DECLINED', 'EXPIRED', 'LEFT')),
  invited_at TEXT,
  invitation_expires_at TEXT,
  responded_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_waitlist_slot_status ON waitlist_entries(event_type_id, slot_start, slot_end, status);

CREATE TABLE IF NOT EXISTS cancellation_logs (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  actor_role TEXT NOT NULL CHECK (actor_role IN ('HOST', 'ATTENDEE', 'SYSTEM')),
  actor_email TEXT NOT NULL,
  trigger_source TEXT NOT NULL CHECK (trigger_source IN ('MANUAL_CANCEL', 'COMMITMENT_DECLINED', 'COMMITMENT_EXPIRED')),
  reason TEXT NOT NULL,
  slot_released INTEGER NOT NULL DEFAULT 1,
  recovery_initiated INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  recipient_email TEXT NOT NULL,
  booking_id TEXT REFERENCES bookings(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  action_url TEXT,
  is_read INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_notifications_recipient ON notifications(recipient_email, is_read, created_at);

CREATE TABLE IF NOT EXISTS meeting_transcripts (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  author_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  author_email TEXT NOT NULL,
  source_type TEXT NOT NULL CHECK (source_type IN ('TRANSCRIPT', 'NOTES')),
  content TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS meeting_summaries (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  transcript_id TEXT NOT NULL REFERENCES meeting_transcripts(id) ON DELETE CASCADE,
  overview TEXT NOT NULL,
  discussion_points_json TEXT NOT NULL,
  decisions_json TEXT NOT NULL,
  follow_up_recommendations_json TEXT NOT NULL,
  suggested_followup_booking_json TEXT,
  model_used TEXT NOT NULL,
  agent_run_id TEXT NOT NULL,
  grounding_source TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS action_items (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  summary_id TEXT NOT NULL REFERENCES meeting_summaries(id) ON DELETE CASCADE,
  description TEXT NOT NULL,
  responsible_person TEXT NOT NULL,
  deadline TEXT,
  priority TEXT NOT NULL DEFAULT 'MEDIUM' CHECK (priority IN ('LOW', 'MEDIUM', 'HIGH')),
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'IN_PROGRESS', 'COMPLETED')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS agent_execution_logs (
  id TEXT PRIMARY KEY,
  agent_name TEXT NOT NULL,
  booking_id TEXT REFERENCES bookings(id) ON DELETE SET NULL,
  event_type TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('SUCCESS', 'FAILED', 'DEGRADED')),
  payload_summary TEXT NOT NULL,
  result_summary TEXT NOT NULL,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  actor_uid TEXT,
  actor_email TEXT NOT NULL,
  action TEXT NOT NULL,
  resource_type TEXT NOT NULL,
  resource_id TEXT NOT NULL,
  details_json TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS scheduled_jobs (
  id TEXT PRIMARY KEY,
  job_type TEXT NOT NULL CHECK (job_type IN ('COMMITMENT_REMINDER', 'COMMITMENT_DEADLINE', 'WAITLIST_EXPIRE', 'FOLLOWUP_REMINDER')),
  idempotency_key TEXT NOT NULL UNIQUE,
  target_id TEXT NOT NULL,
  run_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'RUNNING', 'COMPLETED', 'FAILED', 'CANCELLED')),
  attempts INTEGER NOT NULL DEFAULT 0,
  max_attempts INTEGER NOT NULL DEFAULT 3,
  last_error TEXT,
  payload_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_jobs_due ON scheduled_jobs(status, run_at);

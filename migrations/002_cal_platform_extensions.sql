-- Cal.com Platform Extensions: Webhook Subscriptions & Reschedule Audit
CREATE TABLE IF NOT EXISTS webhooks (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  event_type_id TEXT REFERENCES event_types(id) ON DELETE CASCADE,
  subscriber_url TEXT NOT NULL,
  event_triggers_json TEXT NOT NULL,
  secret TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_webhooks_user ON webhooks(user_id, active);
CREATE INDEX IF NOT EXISTS idx_webhooks_event_type ON webhooks(event_type_id, active);

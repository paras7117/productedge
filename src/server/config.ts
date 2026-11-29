import crypto from 'node:crypto';
import path from 'node:path';

// In-memory cryptographic fallbacks for ephemeral secrets when env vars are unset
const EPHEMERAL_ACTION_SECRET = crypto.randomBytes(32).toString('hex');
const EPHEMERAL_AGENT_SECRET = crypto.randomBytes(32).toString('hex');

function resolveFetchAgentUrl(raw?: string): string {
  const trimmed = (raw || '').trim().replace(/\/+$/, '');
  if (trimmed && /^https?:\/\/.+/i.test(trimmed)) {
    try {
      new URL(trimmed);
      return trimmed;
    } catch {
      // fall through to local default
    }
  }
  return 'http://127.0.0.1:8100';
}

export const config = {
  port: Number(process.env.PORT || 3000),
  dbPath: process.env.KAL_DB_PATH || path.resolve(process.cwd(), '.data', 'kal.db'),
  geminiApiKey: process.env.GEMINI_API_KEY || '',
  appUrl: process.env.APP_URL || 'http://localhost:3000',
  fetchAgentUrl: resolveFetchAgentUrl(process.env.FETCH_AGENT_URL),
  fetchAgentSecret: process.env.FETCH_AGENT_SHARED_SECRET || EPHEMERAL_AGENT_SECRET,
  actionTokenSecret: process.env.ACTION_TOKEN_SECRET || EPHEMERAL_ACTION_SECRET,
  adminEmail: (process.env.ADMIN_EMAIL || 'paras.c26244@nst.rishihood.edu.in').toLowerCase(),
  calendarWebhookUrl: process.env.CALENDAR_WEBHOOK_URL || '',
  calendarWebhookSecret: process.env.CALENDAR_WEBHOOK_SECRET || '',
};

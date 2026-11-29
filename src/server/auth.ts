import crypto from 'node:crypto';
import type { Request, Response, NextFunction } from 'express';
import { initializeApp, getApps } from 'firebase-admin/app';
import { getAuth, type DecodedIdToken } from 'firebase-admin/auth';
import rateLimit from 'express-rate-limit';
import firebaseConfig from '../../firebase-applet-config.json';
import { config } from './config.ts';
import { getDb, newId } from './db.ts';

if (!getApps().length) {
  initializeApp({
    projectId: firebaseConfig.projectId,
  });
}

const adminAuth = getAuth();

export interface AuthenticatedUser {
  id: string;
  uid: string;
  email: string;
  name: string;
  role: 'USER' | 'HOST' | 'ADMIN';
}

export interface AuthRequest extends Request {
  authUser?: AuthenticatedUser;
  firebaseToken?: DecodedIdToken;
}

export function upsertUserFromFirebase(decoded: DecodedIdToken): AuthenticatedUser {
  const db = getDb();
  const email = (decoded.email || '').toLowerCase();
  const name = decoded.name || email.split('@')[0] || 'Kal User';
  const uid = decoded.uid;
  const now = new Date().toISOString();
  const role: 'USER' | 'HOST' | 'ADMIN' = email === config.adminEmail ? 'ADMIN' : 'HOST';

  const existingByUid = db
    .prepare('SELECT id, firebase_uid, email, name, role FROM users WHERE firebase_uid = ? OR email = ? LIMIT 1')
    .get(uid, email) as
    | { id: string; firebase_uid: string | null; email: string; name: string; role: 'USER' | 'HOST' | 'ADMIN' }
    | undefined;

  if (existingByUid) {
    db.prepare('UPDATE users SET firebase_uid = ?, name = ?, updated_at = ? WHERE id = ?').run(
      uid,
      name,
      now,
      existingByUid.id
    );
    return {
      id: existingByUid.id,
      uid,
      email: existingByUid.email,
      name,
      role: existingByUid.role,
    };
  }

  const userId = newId('usr');
  db.prepare(
    `INSERT INTO users (id, firebase_uid, email, name, role, timezone, avatar_url, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, 'UTC', ?, ?, ?)`
  ).run(userId, uid, email, name, role, decoded.picture || null, now, now);

  return { id: userId, uid, email, name, role };
}

export async function optionalAuth(req: AuthRequest, _res: Response, next: NextFunction): Promise<void> {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    next();
    return;
  }

  const token = authHeader.slice('Bearer '.length).trim();
  if (!token) {
    next();
    return;
  }

  try {
    const decoded = await adminAuth.verifyIdToken(token);
    if (decoded.email) {
      req.firebaseToken = decoded;
      req.authUser = upsertUserFromFirebase(decoded);
    }
  } catch {
    // Invalid bearer token will be rejected by requireAuth if route requires authentication
  }
  next();
}

export async function requireAuth(req: AuthRequest, res: Response, next: NextFunction): Promise<void> {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    res.status(401).json({ error: 'Authentication required. Please sign in.' });
    return;
  }

  const token = authHeader.slice('Bearer '.length).trim();
  try {
    const decoded = await adminAuth.verifyIdToken(token);
    if (!decoded.email) {
      res.status(401).json({ error: 'Authenticated account must include a verified email.' });
      return;
    }
    req.firebaseToken = decoded;
    req.authUser = upsertUserFromFirebase(decoded);
    next();
  } catch {
    res.status(401).json({ error: 'Invalid or expired authentication token.' });
  }
}

export interface ActorTokenPayload {
  purpose: 'COMMITMENT' | 'WAITLIST' | 'BOOKING_ACCESS';
  resourceId: string;
  actorRole: 'HOST' | 'ATTENDEE' | 'WAITLIST';
  actorEmail: string;
  exp: number;
}

export function signActionToken(payload: Omit<ActorTokenPayload, 'exp'>, ttlMs = 7 * 24 * 60 * 60 * 1000): string {
  const full: ActorTokenPayload = {
    ...payload,
    exp: Date.now() + ttlMs,
  };
  const encoded = Buffer.from(JSON.stringify(full), 'utf8').toString('base64url');
  const sig = crypto
    .createHmac('sha256', config.actionTokenSecret)
    .update(encoded)
    .digest('base64url');
  return `${encoded}.${sig}`;
}

export function verifyActionToken(token: string): ActorTokenPayload | null {
  if (!token || !token.includes('.')) return null;
  const [encoded, sig] = token.split('.');
  if (!encoded || !sig) return null;
  const expected = crypto
    .createHmac('sha256', config.actionTokenSecret)
    .update(encoded)
    .digest('base64url');
  const sigBuf = Buffer.from(sig);
  const expBuf = Buffer.from(expected);
  if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
    return null;
  }
  try {
    const parsed = JSON.parse(Buffer.from(encoded, 'base64url').toString('utf8')) as ActorTokenPayload;
    if (!parsed || typeof parsed.exp !== 'number' || parsed.exp < Date.now()) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function verifyWebhookSignature(rawBody: string, signatureHeader: string | undefined, secret: string): boolean {
  if (!secret) return false;
  if (!signatureHeader) return false;
  const expected = crypto.createHmac('sha256', secret).update(rawBody).digest('hex');
  const a = Buffer.from(signatureHeader);
  const b = Buffer.from(expected);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

// CSRF / Origin check + strict CORS for trusted APP_URL / same-origin requests
export function originGuard(req: Request, res: Response, next: NextFunction): void {
  const origin = req.headers.origin;
  let configuredOrigin: string | null = null;
  let configuredHost: string | null = null;
  if (config.appUrl && /^https?:\/\//i.test(config.appUrl)) {
    try {
      const u = new URL(config.appUrl);
      configuredOrigin = u.origin;
      configuredHost = u.host;
    } catch {
      // ignore invalid APP_URL
    }
  }

  const forwardedHost = (req.headers['x-forwarded-host'] as string | undefined)?.split(',')[0]?.trim();
  const host = forwardedHost || req.headers.host;

  let isTrustedOrigin = false;
  if (origin) {
    try {
      const originHost = new URL(origin).host;
      isTrustedOrigin =
        (Boolean(host) && originHost === host) ||
        (Boolean(configuredHost) && originHost === configuredHost) ||
        originHost.startsWith('localhost') ||
        originHost.startsWith('127.0.0.1');
    } catch {
      res.status(403).json({ error: 'Invalid Origin header.' });
      return;
    }
  }

  if (origin && isTrustedOrigin) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Action-Token, X-Action-Tokens');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PATCH, PUT, DELETE, OPTIONS');
  } else if (configuredOrigin) {
    res.setHeader('Access-Control-Allow-Origin', configuredOrigin);
    res.setHeader('Vary', 'Origin');
  }

  if (req.method === 'OPTIONS') {
    res.status(204).end();
    return;
  }

  if (req.method === 'GET' || req.method === 'HEAD') {
    next();
    return;
  }

  if (origin && !isTrustedOrigin) {
    res.status(403).json({ error: 'Cross-origin mutation rejected.' });
    return;
  }
  next();
}

export const apiRateLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 240,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many requests, please slow down.' },
});

export function hashIp(ip: string): string {
  return crypto.createHash('sha256').update(ip || 'unknown').digest('hex').slice(0, 16);
}

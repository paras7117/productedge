import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { config } from './config.ts';

let _db: DatabaseSync | null = null;
let _currentPath: string | null = null;

export function getDb(customPath?: string): DatabaseSync {
  const targetPath = customPath || process.env.KAL_DB_PATH || config.dbPath;
  if (_db && _currentPath === targetPath) {
    return _db;
  }
  if (_db) {
    try {
      _db.close();
    } catch {
      // ignore close errors
    }
    _db = null;
  }

  if (targetPath !== ':memory:') {
    const dir = path.dirname(targetPath);
    if (!fs.existsSync(dir)) {
      fs.mkdirSync(dir, { recursive: true });
    }
  }

  const db = new DatabaseSync(targetPath);
  db.exec('PRAGMA journal_mode = WAL;');
  db.exec('PRAGMA foreign_keys = ON;');
  db.exec('PRAGMA busy_timeout = 5000;');

  _db = db;
  _currentPath = targetPath;
  return db;
}

export function resetDbForTests(): void {
  if (_db) {
    try {
      _db.close();
    } catch {
      // ignore
    }
    _db = null;
    _currentPath = null;
  }
}

export function runMigrations(dbInstance?: DatabaseSync): void {
  const db = dbInstance || getDb();
  const migrationsDir = path.resolve(process.cwd(), 'migrations');
  if (!fs.existsSync(migrationsDir)) {
    throw new Error(`Migrations directory not found at ${migrationsDir}`);
  }

  db.exec(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      id TEXT PRIMARY KEY,
      applied_at TEXT NOT NULL
    );
  `);

  const files = fs
    .readdirSync(migrationsDir)
    .filter((f) => f.endsWith('.sql'))
    .sort();

  const checkStmt = db.prepare('SELECT id FROM schema_migrations WHERE id = ?');
  const markStmt = db.prepare('INSERT INTO schema_migrations (id, applied_at) VALUES (?, ?)');

  for (const file of files) {
    const existing = checkStmt.get(file);
    if (!existing) {
      const sql = fs.readFileSync(path.join(migrationsDir, file), 'utf8');
      db.exec('BEGIN IMMEDIATE;');
      try {
        db.exec(sql);
        markStmt.run(file, new Date().toISOString());
        db.exec('COMMIT;');
      } catch (err) {
        db.exec('ROLLBACK;');
        throw err;
      }
    }
  }
}

export function seedCoreCatalog(dbInstance?: DatabaseSync): void {
  const db = dbInstance || getDb();
  const now = new Date().toISOString();

  const countRow = db.prepare('SELECT COUNT(*) as cnt FROM event_types').get() as { cnt: number };
  if (countRow.cnt > 0) {
    return;
  }

  const teamHosts = [
    {
      id: 'usr_host_marketing',
      email: 'marketing-lead@team.kal.com',
      name: 'Elena Vance (Marketing Lead)',
      slug: 'marketing',
      title: 'Marketing Strategy Sync',
      description: 'Campaign alignment, brand launches, and growth pipeline review with our marketing routing group.',
      duration: 30,
      teamName: 'Marketing',
      teamUrl: 'team.kal.com/marketing',
      memberCount: 16,
      leadHours: 24,
      reminderHours: 4,
      policy: 'AUTO_CANCEL_AND_RECOVER',
      waitlistMins: 30,
      priorityMode: 'FIFO',
    },
    {
      id: 'usr_host_sales',
      email: 'sales-lead@team.kal.com',
      name: 'Marcus Chen (Enterprise Sales)',
      slug: 'sales',
      title: 'Enterprise Discovery Call',
      description: 'Solution architecture review and enterprise onboarding with two-sided commitment verification.',
      duration: 30,
      teamName: 'Sales',
      teamUrl: 'team.kal.com/sales',
      memberCount: 32,
      leadHours: 24,
      reminderHours: 6,
      policy: 'AUTO_CANCEL_AND_RECOVER',
      waitlistMins: 20,
      priorityMode: 'PRIORITY_FIRST',
    },
    {
      id: 'usr_host_engineering',
      email: 'eng-lead@team.kal.com',
      name: 'Priya Nair (Engineering)',
      slug: 'engineering',
      title: 'Architecture & Technical Review',
      description: 'Deep-dive technical design session with commitment lock and automated waitlist backfill.',
      duration: 45,
      teamName: 'Engineering',
      teamUrl: 'team.kal.com/engineering',
      memberCount: 42,
      leadHours: 24,
      reminderHours: 4,
      policy: 'AUTO_CANCEL_AND_RECOVER',
      waitlistMins: 30,
      priorityMode: 'FIFO',
    },
    {
      id: 'usr_host_product',
      email: 'product-lead@team.kal.com',
      name: 'Daniel Brooks (Product)',
      slug: 'product',
      title: 'Product Roadmap Briefing',
      description: 'Customer advisory briefing with Fetch.ai post-meeting intelligence and action item extraction.',
      duration: 30,
      teamName: 'Product',
      teamUrl: 'team.kal.com/product',
      memberCount: 24,
      leadHours: 12,
      reminderHours: 2,
      policy: 'AUTO_CANCEL_AND_RECOVER',
      waitlistMins: 30,
      priorityMode: 'FIFO',
    },
  ];

  const insertUser = db.prepare(`
    INSERT OR IGNORE INTO users (id, firebase_uid, email, name, role, timezone, avatar_url, created_at, updated_at)
    VALUES (?, NULL, ?, ?, 'HOST', 'UTC', NULL, ?, ?)
  `);

  const insertEventType = db.prepare(`
    INSERT INTO event_types (
      id, owner_id, slug, title, description, duration_minutes, team_name, team_url,
      member_count, commitment_lead_hours, reminder_lead_hours, non_response_policy,
      waitlist_accept_minutes, waitlist_priority_mode, is_active, created_at, updated_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
  `);

  const insertAvail = db.prepare(`
    INSERT INTO availability (id, user_id, event_type_id, day_of_week, start_time, end_time, timezone, created_at)
    VALUES (?, ?, ?, ?, ?, ?, 'UTC', ?)
  `);

  db.exec('BEGIN IMMEDIATE;');
  try {
    for (const item of teamHosts) {
      insertUser.run(item.id, item.email, item.name, now, now);
      const etId = `et_${item.slug}`;
      insertEventType.run(
        etId,
        item.id,
        item.slug,
        item.title,
        item.description,
        item.duration,
        item.teamName,
        item.teamUrl,
        item.memberCount,
        item.leadHours,
        item.reminderHours,
        item.policy,
        item.waitlistMins,
        item.priorityMode,
        now,
        now
      );

      // Monday (1) through Friday (5), plus Saturday (6) & Sunday (0) 09:00-17:00 UTC for continuous testability
      for (let day = 0; day <= 6; day++) {
        insertAvail.run(`avail_${item.slug}_${day}`, item.id, etId, day, '09:00', '17:00', now);
      }
    }
    db.exec('COMMIT;');
  } catch (err) {
    db.exec('ROLLBACK;');
    throw err;
  }
}

export function newId(prefix: string): string {
  return `${prefix}_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`;
}

export function withTransaction<T>(db: DatabaseSync, fn: () => T): T {
  db.exec('BEGIN IMMEDIATE;');
  try {
    const result = fn();
    db.exec('COMMIT;');
    return result;
  } catch (err) {
    try {
      db.exec('ROLLBACK;');
    } catch {
      // ignore rollback error
    }
    throw err;
  }
}

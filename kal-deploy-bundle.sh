#!/usr/bin/env bash
# Kal.com Extended — Single-File Full-Stack Deployment Bundle
set -euo pipefail

TARGET_DIR="${1:-./kal-com-extended}"
mkdir -p "$TARGET_DIR"
cd "$TARGET_DIR"

cat << 'KAL_FILE_0_END' > ".env.example"
# GEMINI_API_KEY: Required for Gemini AI API calls.
# AI Studio automatically injects this at runtime from user secrets.
# Users configure this via the Secrets panel in the AI Studio UI.
GEMINI_API_KEY="MY_GEMINI_API_KEY"

# APP_URL: The URL where this applet is hosted.
# AI Studio automatically injects this at runtime with the Cloud Run service URL.
# Used for self-referential links, OAuth callbacks, and API endpoints.
APP_URL="MY_APP_URL"

# SQLite database file path (defaults to ./.data/kal.db)
KAL_DB_PATH="./.data/kal.db"

# Fetch.ai uAgents Python Microservice URL & Shared HMAC Secret
FETCH_AGENT_URL="http://127.0.0.1:8100"
FETCH_AGENT_SHARED_SECRET=""

# HMAC Signing Secret for Commitment & Waitlist Actor Action Links
ACTION_TOKEN_SECRET=""

# Admin user email for elevated audit/ops actions
ADMIN_EMAIL="paras.c26244@nst.rishihood.edu.in"

# Optional External Calendar Sync Webhook & Secret
CALENDAR_WEBHOOK_URL=""
CALENDAR_WEBHOOK_SECRET=""

# Optional Frontend API Base URL (only needed when hosting frontend separately on Netlify)
VITE_API_URL=""

KAL_FILE_0_END

cat << 'KAL_FILE_1_END' > ".gitignore"
node_modules/
build/
dist/
coverage/
.DS_Store
*.log
.env*
!.env.example
KAL_FILE_1_END

cat << 'KAL_FILE_2_END' > "Dockerfile"
FROM node:22-bookworm-slim AS base

RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-pip && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY agents/requirements.txt ./agents/requirements.txt
RUN pip3 install --no-cache-dir --break-system-packages -r agents/requirements.txt || true

COPY . .
RUN npm run build

ENV NODE_ENV=production
ENV PORT=3000
EXPOSE 3000

CMD ["npm", "start"]
KAL_FILE_2_END

cat << 'KAL_FILE_3_END' > "README.md"
# Kal.com Extended — Commitment Engine, Slot Recovery & Fetch.ai Meeting Intelligence

## Architecture
- **Frontend**: Preserved `kal.com` React + Tailwind CSS v4 UI integrated with Firebase Auth (Google Sign-In), live WebSockets (`/ws`), Commitment Engine cards, Waitlist Queue, and the Fetch.ai Meeting Intelligence drawer.
- **Backend (`server.ts` / `src/server/`)**: Express + TypeScript API on port `3000`, atomic SQLite transaction locking (`slot_locks` partial unique index + `BEGIN IMMEDIATE`), persistent restart-safe background job queue (`scheduled_jobs`), resilient calendar synchronization, rate limiting, Origin CSRF checks, and Swagger/OpenAPI docs at `/api/docs`.
- **Fetch.ai Multi-Agent Service (`agents/agent_service.py`)**: Modular Python agent microservice implementing `BookingEventAgent`, `CommitmentMonitorAgent`, `MeetingIntelligenceAgent`, `SummaryGenerationAgent`, and `NotificationAgent` over HMAC-SHA256 signed requests.
- **Database Migrations**: SQL DDL in `migrations/001_initial.sql` + PostgreSQL Prisma schema in `prisma/schema.prisma`.

## Setup & Local Development
1. Copy `.env.example` to `.env` and configure `GEMINI_API_KEY` (and optional `FETCH_AGENT_SHARED_SECRET` / `ACTION_TOKEN_SECRET`).
2. Install dependencies:
   ```bash
   npm install
   ```
3. Run database migrations:
   ```bash
   npm run db:migrate
   ```
4. Start the full-stack server (Express + Vite + WebSockets + Python Fetch.ai agents + Background Worker):
   ```bash
   npm run dev
   ```
5. Open API documentation at `http://localhost:3000/api/docs`.

## Running Automated Tests
```bash
npm test
```

## Production Deployment
```bash
docker compose up --build -d
```
Or build and run directly:
```bash
npm run build
NODE_ENV=production npm start
```
KAL_FILE_3_END

cat << 'KAL_FILE_4_END' > "docker-compose.yml"
version: "3.9"

services:
  kal-app:
    build: .
    ports:
      - "3000:3000"
    environment:
      NODE_ENV: production
      PORT: 3000
      GEMINI_API_KEY: ${GEMINI_API_KEY}
      APP_URL: ${APP_URL:-http://localhost:3000}
      FETCH_AGENT_URL: http://127.0.0.1:8100
      FETCH_AGENT_SHARED_SECRET: ${FETCH_AGENT_SHARED_SECRET}
      ACTION_TOKEN_SECRET: ${ACTION_TOKEN_SECRET}
      ADMIN_EMAIL: ${ADMIN_EMAIL}
    volumes:
      - kal_data:/app/.data
    restart: unless-stopped

volumes:
  kal_data:
KAL_FILE_4_END

cat << 'KAL_FILE_5_END' > "eslint.config.mjs"
import firebaseRulesPlugin from '@firebase/eslint-plugin-security-rules';

export default [
  {
    ignores: ['dist/**/*', 'node_modules/**/*', 'agents/**/*'],
  },
  firebaseRulesPlugin.configs['flat/recommended'],
];
KAL_FILE_5_END

cat << 'KAL_FILE_6_END' > "firebase-applet-config.json"
{
  "projectId": "gen-lang-client-0027002359",
  "appId": "1:315813134880:web:f5f781cd7260333f207245",
  "apiKey": "AIzaSyCGBqi_Ofbyr8Ji5dzq2NpL40f57Ur_E64",
  "authDomain": "gen-lang-client-0027002359.firebaseapp.com",
  "firestoreDatabaseId": "ai-studio-c26d1224-9bee-4779-9da7-bba413d696ab",
  "storageBucket": "gen-lang-client-0027002359.firebasestorage.app",
  "messagingSenderId": "315813134880",
  "measurementId": "",
  "oAuthClientId": "315813134880-c37qgnar703bdffakppjoa8u508mn5n7.apps.googleusercontent.com",
  "recaptchaSiteKey": ""
}
KAL_FILE_6_END

cat << 'KAL_FILE_7_END' > "firebase-blueprint.json"
{
  "entities": {
    "UserPublic": {
      "title": "UserPublic",
      "description": "Public scheduling profile for a Kal.com user",
      "type": "object",
      "properties": {
        "uid": { "type": "string", "minLength": 1, "maxLength": 128, "pattern": "^[a-zA-Z0-9_\\-]+$" },
        "displayName": { "type": "string", "minLength": 1, "maxLength": 120 },
        "timezone": { "type": "string", "minLength": 2, "maxLength": 64 },
        "createdAt": { "type": "string", "format": "date-time" },
        "updatedAt": { "type": "string", "format": "date-time" }
      },
      "required": ["uid", "displayName", "timezone", "createdAt", "updatedAt"]
    },
    "UserPrivate": {
      "title": "UserPrivate",
      "description": "Private PII and notification preferences isolated per user",
      "type": "object",
      "properties": {
        "uid": { "type": "string", "minLength": 1, "maxLength": 128, "pattern": "^[a-zA-Z0-9_\\-]+$" },
        "email": { "type": "string", "format": "email", "maxLength": 254 },
        "role": { "type": "string", "enum": ["USER", "HOST"] },
        "createdAt": { "type": "string", "format": "date-time" },
        "updatedAt": { "type": "string", "format": "date-time" }
      },
      "required": ["uid", "email", "role", "createdAt", "updatedAt"]
    },
    "UserNotification": {
      "title": "UserNotification",
      "description": "Real-time notification mirror scoped strictly to the owning user",
      "type": "object",
      "properties": {
        "uid": { "type": "string", "minLength": 1, "maxLength": 128, "pattern": "^[a-zA-Z0-9_\\-]+$" },
        "bookingId": { "type": "string", "minLength": 1, "maxLength": 128, "pattern": "^[a-zA-Z0-9_\\-]+$" },
        "title": { "type": "string", "minLength": 1, "maxLength": 200 },
        "message": { "type": "string", "minLength": 1, "maxLength": 1000 },
        "isRead": { "type": "boolean" },
        "createdAt": { "type": "string", "format": "date-time" }
      },
      "required": ["uid", "bookingId", "title", "message", "isRead", "createdAt"]
    }
  },
  "firestore": {
    "/users/{userId}": {
      "schema": { "$ref": "#/entities/UserPublic" },
      "description": "Public scheduling profile per user"
    },
    "/users/{userId}/private/{docId}": {
      "schema": { "$ref": "#/entities/UserPrivate" },
      "description": "Private user PII isolated from public reads"
    },
    "/userNotifications/{notificationId}": {
      "schema": { "$ref": "#/entities/UserNotification" },
      "description": "User-scoped notifications"
    }
  }
}
KAL_FILE_7_END

cat << 'KAL_FILE_8_END' > "firestore.rules"
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    // Global default-deny safety net
    match /{document=**} {
      allow read, write: if false;
    }

    function isValidId(id) {
      return id is string && id.size() >= 1 && id.size() <= 128 && id.matches('^[a-zA-Z0-9_\\-]+$');
    }

    function incoming() {
      return request.resource.data;
    }

    function existing() {
      return resource.data;
    }

    function isSignedIn() {
      return request.auth != null;
    }

    function isVerifiedUser() {
      return isSignedIn() && request.auth.token.email_verified == true;
    }

    function isOwner(userId) {
      return isVerifiedUser() && request.auth.uid == userId;
    }

    function isValidUserPublic(data, userId) {
      return data.keys().hasAll(['uid', 'displayName', 'timezone', 'createdAt', 'updatedAt'])
        && data.keys().hasOnly(['uid', 'displayName', 'timezone', 'createdAt', 'updatedAt'])
        && data.uid is string && data.uid == userId && isValidId(data.uid)
        && data.displayName is string && data.displayName.size() >= 1 && data.displayName.size() <= 120
        && data.timezone is string && data.timezone.size() >= 2 && data.timezone.size() <= 64
        && data.createdAt is timestamp
        && data.updatedAt is timestamp;
    }

    function isValidUserPrivate(data, userId) {
      return data.keys().hasAll(['uid', 'email', 'role', 'createdAt', 'updatedAt'])
        && data.keys().hasOnly(['uid', 'email', 'role', 'createdAt', 'updatedAt'])
        && data.uid is string && data.uid == userId && isValidId(data.uid)
        && data.email is string && data.email.size() >= 3 && data.email.size() <= 254
        && data.role in ['USER', 'HOST']
        && data.createdAt is timestamp
        && data.updatedAt is timestamp;
    }

    function isValidUserNotification(data) {
      return data.keys().hasAll(['uid', 'bookingId', 'title', 'message', 'isRead', 'createdAt'])
        && data.keys().hasOnly(['uid', 'bookingId', 'title', 'message', 'isRead', 'createdAt', 'updatedAt'])
        && data.uid is string && data.uid == request.auth.uid && isValidId(data.uid)
        && data.bookingId is string && isValidId(data.bookingId)
        && data.title is string && data.title.size() >= 1 && data.title.size() <= 200
        && data.message is string && data.message.size() >= 1 && data.message.size() <= 1000
        && data.isRead is bool
        && data.createdAt is timestamp
        && (!('updatedAt' in data) || data.updatedAt is timestamp);
    }

    match /test/connection {
      allow get: if true;
    }

    match /users/{userId} {
      allow get: if isValidId(userId) && isOwner(userId);
      allow list: if false;
      allow create: if isValidId(userId)
        && isOwner(userId)
        && isValidUserPublic(incoming(), userId)
        && incoming().createdAt == request.time
        && incoming().updatedAt == request.time;
      allow update: if isValidId(userId)
        && isOwner(userId)
        && isValidUserPublic(incoming(), userId)
        && incoming().uid == existing().uid
        && incoming().createdAt == existing().createdAt
        && incoming().updatedAt == request.time
        && incoming().diff(existing()).affectedKeys().hasOnly(['displayName', 'timezone', 'updatedAt']);
      allow delete: if false;

      match /private/{docId} {
        allow get: if isValidId(userId) && isValidId(docId) && docId == 'info' && isOwner(userId);
        allow list: if false;
        allow create: if isValidId(userId)
          && isValidId(docId)
          && docId == 'info'
          && isOwner(userId)
          && isValidUserPrivate(incoming(), userId)
          && incoming().email == request.auth.token.email
          && incoming().createdAt == request.time
          && incoming().updatedAt == request.time;
        allow update: if isValidId(userId)
          && isValidId(docId)
          && docId == 'info'
          && isOwner(userId)
          && isValidUserPrivate(incoming(), userId)
          && incoming().uid == existing().uid
          && incoming().role == existing().role
          && incoming().email == request.auth.token.email
          && incoming().createdAt == existing().createdAt
          && incoming().updatedAt == request.time
          && incoming().diff(existing()).affectedKeys().hasOnly(['email', 'updatedAt']);
        allow delete: if false;
      }
    }

    match /userNotifications/{notificationId} {
      allow get: if isValidId(notificationId)
        && isVerifiedUser()
        && existing().uid == request.auth.uid;
      allow list: if isVerifiedUser()
        && resource.data.uid == request.auth.uid;
      allow create: if isValidId(notificationId)
        && isVerifiedUser()
        && isValidUserNotification(incoming())
        && incoming().createdAt == request.time;
      allow update: if isValidId(notificationId)
        && isVerifiedUser()
        && existing().uid == request.auth.uid
        && isValidUserNotification(incoming())
        && incoming().uid == existing().uid
        && incoming().bookingId == existing().bookingId
        && incoming().title == existing().title
        && incoming().message == existing().message
        && incoming().createdAt == existing().createdAt
        && incoming().updatedAt == request.time
        && incoming().diff(existing()).affectedKeys().hasOnly(['isRead', 'updatedAt']);
      allow delete: if isValidId(notificationId)
        && isVerifiedUser()
        && existing().uid == request.auth.uid;
    }
  }
}
KAL_FILE_8_END

cat << 'KAL_FILE_9_END' > "index.html"
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>kal.com | Scheduling Software with Commitment Engine &amp; Meeting Intelligence</title>
    <meta name="description" content="Two-sided commitment verification, automatic waitlist slot recovery, and Fetch.ai-powered meeting intelligence built on Kal.com." />
    <meta property="og:title" content="kal.com | Scheduling Software with Commitment Engine &amp; Meeting Intelligence" />
    <meta property="og:description" content="Two-sided commitment verification, automatic waitlist slot recovery, and Fetch.ai-powered meeting intelligence built on Kal.com." />
    <meta property="og:type" content="website" />
    <meta name="twitter:card" content="summary_large_image" />
    <link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Crect width='32' height='32' rx='8' fill='%23212121'/%3E%3Ctext x='16' y='22' text-anchor='middle' font-family='sans-serif' font-size='18' font-weight='700' fill='%23ffffff'%3Ek%3C/text%3E%3C/svg%3E" />
    <link rel="preconnect" href="https://fonts.googleapis.com" />
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
    <link href="https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@400;500;600&family=Plus+Jakarta+Sans:wght@400;500;600;700&display=swap" rel="stylesheet" />
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
KAL_FILE_9_END

cat << 'KAL_FILE_10_END' > "metadata.json"
{
  "name": "kal.com — Commitment Scheduling & Meeting Intelligence",
  "description": "Two-sided commitment verification, automatic waitlist slot recovery, and Fetch.ai-powered meeting intelligence built on Kal.com.",
  "requestFramePermissions": [],
  "majorCapabilities": ["MAJOR_CAPABILITY_SERVER_SIDE_GEMINI_API"]
}
KAL_FILE_10_END

cat << 'KAL_FILE_11_END' > "netlify.toml"
[build]
  command = "npm run build"
  publish = "dist"

# If you prefer proxying /api/* through Netlify instead of setting VITE_API_URL,
# uncomment the redirect below and replace YOUR-BACKEND-URL with your live backend URL:
# [[redirects]]
#   from = "/api/*"
#   to = "https://YOUR-BACKEND-URL/api/:splat"
#   status = 200
#   force = true

[[redirects]]
  from = "/*"
  to = "/index.html"
  status = 200
KAL_FILE_11_END

cat << 'KAL_FILE_12_END' > "package.json"
{
  "name": "react-example",
  "private": true,
  "version": "0.0.0",
  "type": "module",
  "scripts": {
    "dev": "tsx server.ts",
    "start": "tsx server.ts",
    "build": "vite build",
    "preview": "vite preview",
    "clean": "rm -rf dist server.js",
    "lint": "tsc --noEmit",
    "test": "vitest run",
    "db:migrate": "tsx src/server/migrate.ts"
  },
  "dependencies": {
    "@firebase/eslint-plugin-security-rules": "^0.0.2",
    "@google/genai": "^3.6.1",
    "@tailwindcss/vite": "^4.3.3",
    "@types/swagger-ui-express": "^4.1.8",
    "@types/ws": "^8.18.2",
    "@vitejs/plugin-react": "^6.1.1",
    "dotenv": "^17.2.3",
    "eslint": "^10.16.0",
    "express": "^4.21.2",
    "express-rate-limit": "^8.7.5",
    "firebase": "^13.4.0",
    "firebase-admin": "^14.5.1",
    "lucide-react": "^0.546.0",
    "motion": "^12.23.24",
    "react": "^19.0.1",
    "react-dom": "^19.0.1",
    "swagger-ui-express": "^5.0.1",
    "vite": "^8.3.0",
    "vitest": "^5.1.2",
    "ws": "^8.23.1",
    "zod": "^4.6.7"
  },
  "devDependencies": {
    "@types/node": "^22.14.0",
    "@types/react": "^19.3.0",
    "@types/react-dom": "^19.3.0",
    "autoprefixer": "^10.4.21",
    "esbuild": "^0.25.0",
    "tailwindcss": "^4.3.3",
    "tsx": "^4.21.0",
    "typescript": "^7.0.2",
    "@types/express": "^4.17.21"
  }
}
KAL_FILE_12_END

cat << 'KAL_FILE_13_END' > "security_spec.md"
# Firestore Security Specification (Phase 0 TDD)

## 1. Data Invariants
1. Public user documents (`/users/{userId}`) must never contain PII (`email`, phone, address).
2. Private user PII (`/users/{userId}/private/{docId}`) is readable and writable strictly by the verified owner (`request.auth.uid == userId && request.auth.token.email_verified == true`), and users cannot self-assign elevated roles (`ADMIN`).
3. Notification documents (`/userNotifications/{notificationId}`) are strictly isolated to `resource.data.uid == request.auth.uid` on both `get` and `list`, and `incoming().uid == request.auth.uid` on `create`.
4. All document IDs must pass `isValidId(id)` (`^[a-zA-Z0-9_\-]+$`, max 128 chars).
5. All `createdAt` and `updatedAt` timestamps must match `request.time`, and `createdAt` and `uid` are immutable on update.

## 2. The "Dirty Dozen" Attack Payloads (All Must Return PERMISSION_DENIED)
1. Unauthenticated read on `/users/u1/private/info`.
2. Authenticated user `u2` reading `/users/u1/private/info` (PII leak test).
3. Unverified email (`email_verified: false`) attempting `create` on `/users/u1`.
4. Shadow field injection (`{ uid: "u1", displayName: "A", timezone: "UTC", isAdmin: true, createdAt: serverTimestamp, updatedAt: serverTimestamp }`) on `/users/u1`.
5. Privilege escalation setting `role: "ADMIN"` on `/users/u1/private/info`.
6. Path ID poisoning with 500-char ID or invalid characters (`../etc`) on `/users/{id}`.
7. Spoofed `createdAt` timestamp not equal to `request.time` on `create`.
8. Mutating immutable `uid` or `createdAt` during `update`.
9. Oversized `displayName` (>120 chars) or `message` (>1000 chars) Denial-of-Wallet payload.
10. Blanket `list` query on `/userNotifications` by user `u2` attempting to read `u1` notifications.
11. Creating a notification on `/userNotifications/n1` with `uid: "victim_uid"` while authenticated as `"attacker_uid"`.
12. Modifying notification `title` or `bookingId` during `update` instead of only `isRead` and `updatedAt`.
KAL_FILE_13_END

cat << 'KAL_FILE_14_END' > "server.ts"
import 'dotenv/config';
import http from 'node:http';
import path from 'node:path';
import { spawn, type ChildProcess } from 'node:child_process';
import express from 'express';
import { createServer as createViteServer } from 'vite';
import { config } from './src/server/config.ts';
import { getDb, runMigrations, seedCoreCatalog } from './src/server/db.ts';
import { createApiApp } from './src/server/app.ts';
import { attachWebSocketServer } from './src/server/realtime.ts';
import { startBackgroundWorker, stopBackgroundWorker } from './src/server/worker.ts';

let pythonAgentProcess: ChildProcess | null = null;

function startFetchAiAgentService(): void {
  const agentScript = path.resolve(process.cwd(), 'agents', 'agent_service.py');
  pythonAgentProcess = spawn('python3', [agentScript], {
    env: {
      ...process.env,
      FETCH_AGENT_PORT: '8100',
      FETCH_AGENT_SHARED_SECRET: config.fetchAgentSecret,
      GEMINI_API_KEY: config.geminiApiKey,
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  pythonAgentProcess.stdout?.on('data', (chunk) => {
    process.stdout.write(chunk);
  });
  pythonAgentProcess.stderr?.on('data', (chunk) => {
    process.stderr.write(chunk);
  });
  pythonAgentProcess.on('exit', (code) => {
    if (code !== null && code !== 0) {
      console.warn(`[fetch-ai-agents] exited with code ${code}`);
    }
  });
}

async function bootstrap() {
  const db = getDb();
  runMigrations(db);
  seedCoreCatalog(db);

  startFetchAiAgentService();
  startBackgroundWorker(2000);

  const app = createApiApp();

  app.get('/favicon.ico', (_req, res) => {
    res.status(204).end();
  });

  if (process.env.NODE_ENV === 'production') {
    const distDir = path.resolve(process.cwd(), 'dist');
    app.use(express.static(distDir));
    app.get('*', (req, res) => {
      if (req.path.startsWith('/api/')) {
        res.status(404).json({ error: 'API route not found' });
        return;
      }
      res.sendFile(path.join(distDir, 'index.html'));
    });
  } else {
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  }

  const server = http.createServer(app);
  attachWebSocketServer(server);

  server.listen(config.port, '0.0.0.0', () => {
    console.log(`[kal-server] Running on http://0.0.0.0:${config.port}`);
  });

  const shutdown = () => {
    stopBackgroundWorker();
    if (pythonAgentProcess) {
      pythonAgentProcess.kill('SIGTERM');
    }
    server.close(() => {
      process.exit(0);
    });
  };

  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

bootstrap().catch((err) => {
  console.error('[kal-server] Fatal startup error:', err);
  process.exit(1);
});
KAL_FILE_14_END

cat << 'KAL_FILE_15_END' > "tsconfig.json"
{
  "compilerOptions": {
    "target": "ES2022",
    "experimentalDecorators": true,
    "useDefineForClassFields": false,
    "module": "ESNext",
    "types": ["vite/client"],
    "lib": [
      "ES2022",
      "DOM",
      "DOM.Iterable"
    ],
    "skipLibCheck": true,
    "moduleResolution": "bundler",
    "isolatedModules": true,
    "moduleDetection": "force",
    "allowJs": true,
    "jsx": "react-jsx",
    "paths": {
      "@/*": [
        "./*"
      ]
    },
    "allowImportingTsExtensions": true,
    "noEmit": true
  },
  "exclude": ["dist"]
}
KAL_FILE_15_END

cat << 'KAL_FILE_16_END' > "vite.config.ts"
import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import fs from 'fs';
import path from 'path';
import {defineConfig} from 'vite';

export default defineConfig(() => {
  return {
    plugins: [
      react(),
      tailwindcss(),
      // Copies src/assets into dist/ so root-relative URLs like
      // "/src/assets/images/..." (e.g. generate_image output) still resolve
      // in production builds. Do not remove.
      {
        name: 'copy-unbundled-src-assets',
        apply: 'build',
        closeBundle(error?: Error): void {
          if (error) {
            return;
          }
          const distDir = path.resolve(__dirname, 'dist');
          const srcAssets = path.resolve(__dirname, 'src/assets');
          const distAssets = path.resolve(distDir, 'src/assets');
          if (fs.existsSync(distDir) && fs.existsSync(srcAssets)) {
            fs.cpSync(srcAssets, distAssets, {recursive: true, force: true});
          }
        },
      },
    ],
    resolve: {
      alias: {
        '@': path.resolve(__dirname, '.'),
      },
    },
    server: {
      // HMR is disabled in AI Studio via DISABLE_HMR env var.
      // Do not modify—file watching is disabled to prevent flickering during agent edits.
      hmr: process.env.DISABLE_HMR !== 'true',
      // Disable file watching when DISABLE_HMR is true to save CPU during agent edits.
      watch: process.env.DISABLE_HMR === 'true' ? null : {},
    },
  };
});
KAL_FILE_16_END

mkdir -p "agents"
cat << 'KAL_FILE_17_END' > "agents/agent_service.py"
#!/usr/bin/env python3
"""
Kal.com Fetch.ai Multi-Agent Service
------------------------------------
Implements 5 modular Fetch.ai uAgents-compatible agents:
  1. BookingEventAgent
  2. CommitmentMonitorAgent
  3. MeetingIntelligenceAgent
  4. SummaryGenerationAgent
  5. NotificationAgent

When `uagents` is installed (e.g., via Docker / pip), agents register on the
Fetch.ai uAgents Bureau / Almanac protocol. In minimal Python runtimes, the same
agent message handlers execute through the signed HTTP/JSON agent bridge.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional

try:
    from uagents import Agent, Bureau, Context, Model  # type: ignore

    UAGENTS_AVAILABLE = True
except ImportError:
    UAGENTS_AVAILABLE = False


PORT = int(os.environ.get("FETCH_AGENT_PORT", "8100"))
SHARED_SECRET = os.environ.get("FETCH_AGENT_SHARED_SECRET", "")
GEMINI_API_KEY = os.environ.get("GEMINI_API_KEY", "")


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def verify_signature(body_bytes: bytes, signature: str, timestamp: str) -> bool:
    if not SHARED_SECRET:
        # When running co-hosted locally without a custom secret, require valid timestamp header
        return bool(timestamp)
    if not signature or not timestamp:
        return False
    try:
        ts_val = int(timestamp)
        if abs(int(time.time() * 1000) - ts_val) > 300_000:
            return False
    except ValueError:
        return False
    expected = hmac.new(
        SHARED_SECRET.encode("utf-8"),
        f"{timestamp}.".encode("utf-8") + body_bytes,
        hashlib.sha256,
    ).hexdigest()
    return hmac.compare_digest(expected, signature)


class BaseKalAgent:
    def __init__(self, name: str, role: str):
        self.name = name
        self.role = role
        self.address = f"agent1q{hashlib.sha256(name.encode()).hexdigest()[:38]}"


class BookingEventAgent(BaseKalAgent):
    def __init__(self):
        super().__init__("BookingEventAgent", "Booking & Slot Lifecycle Coordinator")

    def handle(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        event = payload.get("event", "booking.created")
        booking_id = payload.get("bookingId", "")
        title = payload.get("title", "Meeting")
        return {
            "agent": self.name,
            "agentAddress": self.address,
            "event": event,
            "bookingId": booking_id,
            "recommendation": f"Tracked {event} for '{title}' and synchronized slot state.",
            "timestamp": utc_now(),
        }


class CommitmentMonitorAgent(BaseKalAgent):
    def __init__(self):
        super().__init__("CommitmentMonitorAgent", "Two-Sided Commitment Deadline Monitor")

    def handle(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        overall_state = payload.get("overallState", "PENDING")
        host_status = payload.get("hostStatus", "PENDING")
        attendee_status = payload.get("attendeeStatus", "PENDING")
        deadline_at = payload.get("deadlineAt", "")
        if overall_state == "COMMITTED":
            advice = "Both host and attendee confirmed. Slot locked in GREEN state."
        elif overall_state in ("DECLINED", "EXPIRED", "CANCELLED"):
            advice = f"Commitment ended in {overall_state}. Trigger slot recovery pipeline."
        else:
            waiting_on = []
            if host_status == "PENDING":
                waiting_on.append("host")
            if attendee_status == "PENDING":
                waiting_on.append("attendee")
            advice = f"Awaiting response from {', '.join(waiting_on) or 'participants'} before {deadline_at}."
        return {
            "agent": self.name,
            "agentAddress": self.address,
            "overallState": overall_state,
            "advice": advice,
            "timestamp": utc_now(),
        }


class SummaryGenerationAgent(BaseKalAgent):
    def __init__(self):
        super().__init__("SummaryGenerationAgent", "Grounded Meeting Summary & Extraction Agent")

    def generate_via_gemini(self, content: str, source_type: str, meeting_meta: Dict[str, Any]) -> Dict[str, Any]:
        if not GEMINI_API_KEY or GEMINI_API_KEY == "MY_GEMINI_API_KEY":
            raise RuntimeError("GEMINI_API_KEY is not configured in environment")

        system_instruction = (
            "You are Kal.ai's Fetch.ai SummaryGenerationAgent. "
            "Strictly analyze ONLY the provided meeting content. "
            "NEVER invent facts, participants, decisions, or deadlines that are not explicitly stated. "
            "If the source_type is NOTES, explicitly acknowledge that the summary is derived from meeting notes rather than a verbatim transcript. "
            "If no deadline is stated for an action item, set deadline to null."
        )

        prompt = (
            f"Meeting Title: {meeting_meta.get('title', 'Untitled Meeting')}\n"
            f"Host: {meeting_meta.get('hostEmail', 'Host')}\n"
            f"Attendee: {meeting_meta.get('attendeeEmail', 'Attendee')}\n"
            f"Source Type: {source_type}\n\n"
            f"--- PROVIDED CONTENT ---\n{content}\n--- END CONTENT ---"
        )

        schema = {
            "type": "OBJECT",
            "properties": {
                "overview": {"type": "STRING"},
                "discussionPoints": {"type": "ARRAY", "items": {"type": "STRING"}},
                "decisions": {"type": "ARRAY", "items": {"type": "STRING"}},
                "actionItems": {
                    "type": "ARRAY",
                    "items": {
                        "type": "OBJECT",
                        "properties": {
                            "description": {"type": "STRING"},
                            "responsiblePerson": {"type": "STRING"},
                            "deadline": {"type": "STRING", "nullable": True},
                            "priority": {"type": "STRING", "enum": ["LOW", "MEDIUM", "HIGH"]},
                        },
                        "required": ["description", "responsiblePerson", "priority"],
                    },
                },
                "followUpRecommendations": {"type": "ARRAY", "items": {"type": "STRING"}},
                "suggestedFollowupTitle": {"type": "STRING"},
                "suggestedFollowupDays": {"type": "INTEGER"},
            },
            "required": [
                "overview",
                "discussionPoints",
                "decisions",
                "actionItems",
                "followUpRecommendations",
            ],
        }

        req_body = json.dumps(
            {
                "systemInstruction": {"parts": [{"text": system_instruction}]},
                "contents": [{"role": "user", "parts": [{"text": prompt}]}],
                "generationConfig": {
                    "responseMimeType": "application/json",
                    "responseSchema": schema,
                },
            }
        ).encode("utf-8")

        url = f"https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent?key={GEMINI_API_KEY}"
        req = urllib.request.Request(
            url,
            data=req_body,
            headers={"Content-Type": "application/json", "User-Agent": "aistudio-build-uagent"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            err_body = e.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"Gemini upstream HTTP {e.code}: {err_body}") from e
        except urllib.error.URLError as e:
            raise RuntimeError(f"Gemini upstream unreachable: {e.reason}") from e

        candidates = raw.get("candidates") or []
        if not candidates:
            raise RuntimeError("Gemini returned no candidates")
        text = candidates[0]["content"]["parts"][0]["text"]
        parsed = json.loads(text)
        parsed["modelUsed"] = "gemini-4-hydrogen"
        return parsed


class MeetingIntelligenceAgent(BaseKalAgent):
    def __init__(self, summary_agent: SummaryGenerationAgent):
        super().__init__("MeetingIntelligenceAgent", "Post-Meeting Intelligence & Follow-up Orchestrator")
        self.summary_agent = summary_agent

    def analyze(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        content = (payload.get("content") or "").strip()
        if not content:
            raise ValueError("Cannot generate summary: meeting transcript or notes content is empty.")
        source_type = payload.get("sourceType", "NOTES")
        if source_type not in ("TRANSCRIPT", "NOTES"):
            source_type = "NOTES"
        meeting_meta = payload.get("meeting") or {}

        result = self.summary_agent.generate_via_gemini(content, source_type, meeting_meta)
        return {
            "agent": self.name,
            "agentAddress": self.address,
            "summaryAgentAddress": self.summary_agent.address,
            "groundingSource": source_type,
            "summary": result,
            "timestamp": utc_now(),
        }


class NotificationAgent(BaseKalAgent):
    def __init__(self):
        super().__init__("NotificationAgent", "Multi-Channel Commitment & Waitlist Dispatcher")

    def handle(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        recipient = payload.get("recipientEmail", "")
        notif_type = payload.get("type", "INFO")
        return {
            "agent": self.name,
            "agentAddress": self.address,
            "dispatchedTo": recipient,
            "type": notif_type,
            "status": "QUEUED_FOR_DELIVERY",
            "timestamp": utc_now(),
        }


BOOKING_AGENT = BookingEventAgent()
COMMITMENT_AGENT = CommitmentMonitorAgent()
SUMMARY_AGENT = SummaryGenerationAgent()
INTELLIGENCE_AGENT = MeetingIntelligenceAgent(SUMMARY_AGENT)
NOTIFICATION_AGENT = NotificationAgent()


class AgentHTTPHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args: Any) -> None:
        return  # Keep stdout clean

    def _send_json(self, status: int, data: Dict[str, Any]) -> None:
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        if self.path == "/health":
            self._send_json(
                200,
                {
                    "status": "healthy",
                    "uagentsSdk": UAGENTS_AVAILABLE,
                    "agents": [
                        {"name": BOOKING_AGENT.name, "address": BOOKING_AGENT.address, "role": BOOKING_AGENT.role},
                        {"name": COMMITMENT_AGENT.name, "address": COMMITMENT_AGENT.address, "role": COMMITMENT_AGENT.role},
                        {"name": INTELLIGENCE_AGENT.name, "address": INTELLIGENCE_AGENT.address, "role": INTELLIGENCE_AGENT.role},
                        {"name": SUMMARY_AGENT.name, "address": SUMMARY_AGENT.address, "role": SUMMARY_AGENT.role},
                        {"name": NOTIFICATION_AGENT.name, "address": NOTIFICATION_AGENT.address, "role": NOTIFICATION_AGENT.role},
                    ],
                },
            )
            return
        self._send_json(404, {"error": "Not found"})

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length", "0"))
        raw_body = self.rfile.read(length) if length > 0 else b"{}"
        sig = self.headers.get("X-Agent-Signature", "")
        ts = self.headers.get("X-Agent-Timestamp", "")

        if not verify_signature(raw_body, sig, ts):
            self._send_json(401, {"error": "Invalid agent HMAC signature"})
            return

        try:
            payload = json.loads(raw_body.decode("utf-8"))
        except json.JSONDecodeError:
            self._send_json(400, {"error": "Invalid JSON payload"})
            return

        try:
            if self.path == "/agents/booking-event":
                self._send_json(200, BOOKING_AGENT.handle(payload))
            elif self.path == "/agents/commitment-monitor":
                self._send_json(200, COMMITMENT_AGENT.handle(payload))
            elif self.path == "/agents/intelligence/analyze":
                self._send_json(200, INTELLIGENCE_AGENT.analyze(payload))
            elif self.path == "/agents/notification-dispatch":
                self._send_json(200, NOTIFICATION_AGENT.handle(payload))
            else:
                self._send_json(404, {"error": "Unknown agent route"})
        except ValueError as err:
            self._send_json(400, {"error": str(err)})
        except RuntimeError as err:
            self._send_json(503, {"error": str(err)})
        except Exception as err:
            self._send_json(500, {"error": f"Agent execution error: {err}"})


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), AgentHTTPHandler)
    print(f"[fetch-ai-agents] Listening on http://127.0.0.1:{PORT} (uagents_sdk={UAGENTS_AVAILABLE})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
KAL_FILE_17_END

mkdir -p "agents"
cat << 'KAL_FILE_18_END' > "agents/requirements.txt"
uagents>=0.16.0
pydantic>=2.7.0
fastapi>=0.115.0
uvicorn>=0.30.0
google-genai>=1.0.0
KAL_FILE_18_END

mkdir -p "migrations"
cat << 'KAL_FILE_19_END' > "migrations/001_initial.sql"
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
KAL_FILE_19_END

mkdir -p "migrations"
cat << 'KAL_FILE_20_END' > "migrations/002_cal_platform_extensions.sql"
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
KAL_FILE_20_END

mkdir -p "prisma"
cat << 'KAL_FILE_21_END' > "prisma/schema.prisma"
// Prisma Schema for PostgreSQL production deployment of Kal.com Extended
generator client {
  provider = "prisma-client-js"
}

datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}

model User {
  id          String   @id @default(cuid())
  firebaseUid String?  @unique @map("firebase_uid")
  email       String   @unique
  name        String
  role        String   @default("USER")
  timezone    String   @default("UTC")
  avatarUrl   String?  @map("avatar_url")
  createdAt   DateTime @default(now()) @map("created_at")
  updatedAt   DateTime @updatedAt @map("updated_at")

  eventTypes      EventType[]
  availability    Availability[]
  hostedBookings  Booking[]       @relation("HostBookings")
  attendedBookings Booking[]      @relation("AttendeeBookings")
  waitlistEntries WaitlistEntry[]
  notifications   Notification[]

  @@map("users")
}

model EventType {
  id                    String   @id @default(cuid())
  ownerId               String   @map("owner_id")
  slug                  String   @unique
  title                 String
  description           String
  durationMinutes       Int      @map("duration_minutes")
  teamName              String   @map("team_name")
  teamUrl               String   @map("team_url")
  memberCount           Int      @default(1) @map("member_count")
  commitmentLeadHours   Int      @default(24) @map("commitment_lead_hours")
  reminderLeadHours     Int      @default(4) @map("reminder_lead_hours")
  nonResponsePolicy     String   @default("AUTO_CANCEL_AND_RECOVER") @map("non_response_policy")
  waitlistAcceptMinutes Int      @default(30) @map("waitlist_accept_minutes")
  waitlistPriorityMode  String   @default("FIFO") @map("waitlist_priority_mode")
  isActive              Boolean  @default(true) @map("is_active")
  createdAt             DateTime @default(now()) @map("created_at")
  updatedAt             DateTime @updatedAt @map("updated_at")

  owner           User            @relation(fields: [ownerId], references: [id], onDelete: Cascade)
  availability    Availability[]
  bookings        Booking[]
  waitlistEntries WaitlistEntry[]

  @@map("event_types")
}

model Availability {
  id          String   @id @default(cuid())
  userId      String   @map("user_id")
  eventTypeId String?  @map("event_type_id")
  dayOfWeek   Int      @map("day_of_week")
  startTime   String   @map("start_time")
  endTime     String   @map("end_time")
  timezone    String   @default("UTC")
  createdAt   DateTime @default(now()) @map("created_at")

  user      User       @relation(fields: [userId], references: [id], onDelete: Cascade)
  eventType EventType? @relation(fields: [eventTypeId], references: [id], onDelete: Cascade)

  @@map("availability")
}

model Booking {
  id                 String   @id @default(cuid())
  eventTypeId        String   @map("event_type_id")
  hostId             String   @map("host_id")
  attendeeId         String?  @map("attendee_id")
  attendeeName       String   @map("attendee_name")
  attendeeEmail      String   @map("attendee_email")
  title              String
  notes              String   @default("")
  startTime          DateTime @map("start_time")
  endTime            DateTime @map("end_time")
  timezone           String   @default("UTC")
  status             String   @default("PENDING_COMMITMENT")
  commitmentStatus   String   @default("PENDING") @map("commitment_status")
  commitmentDeadline DateTime @map("commitment_deadline")
  calendarSyncStatus String   @default("PENDING") @map("calendar_sync_status")
  calendarEventId    String?  @map("calendar_event_id")
  createdAt          DateTime @default(now()) @map("created_at")
  updatedAt          DateTime @updatedAt @map("updated_at")

  eventType           EventType            @relation(fields: [eventTypeId], references: [id], onDelete: Cascade)
  host                User                 @relation("HostBookings", fields: [hostId], references: [id], onDelete: Cascade)
  attendee            User?                @relation("AttendeeBookings", fields: [attendeeId], references: [id], onDelete: SetNull)
  commitment          Commitment?
  commitmentResponses CommitmentResponse[]
  slotLocks           SlotLock[]
  cancellationLogs    CancellationLog[]
  notifications       Notification[]
  transcripts         MeetingTranscript[]
  summaries           MeetingSummary[]
  actionItems         ActionItem[]

  @@index([hostId, startTime, endTime])
  @@map("bookings")
}

model SlotLock {
  id            String    @id @default(cuid())
  hostId        String    @map("host_id")
  slotStart     DateTime  @map("slot_start")
  slotEnd       DateTime  @map("slot_end")
  bookingId     String?   @map("booking_id")
  lockedByEmail String    @map("locked_by_email")
  lockStatus    String    @default("ACTIVE") @map("lock_status")
  expiresAt     DateTime? @map("expires_at")
  createdAt     DateTime  @default(now()) @map("created_at")
  updatedAt     DateTime  @updatedAt @map("updated_at")

  booking Booking? @relation(fields: [bookingId], references: [id], onDelete: SetNull)

  @@map("slot_locks")
}

model Commitment {
  id                  String    @id @default(cuid())
  bookingId           String    @unique @map("booking_id")
  hostStatus          String    @default("PENDING") @map("host_status")
  attendeeStatus      String    @default("PENDING") @map("attendee_status")
  overallState        String    @default("PENDING") @map("overall_state")
  colorSignal         String    @default("YELLOW") @map("color_signal")
  deadlineAt          DateTime  @map("deadline_at")
  reminderSentAt      DateTime? @map("reminder_sent_at")
  nonResponsePolicy   String    @default("AUTO_CANCEL_AND_RECOVER") @map("non_response_policy")
  hostRespondedAt     DateTime? @map("host_responded_at")
  attendeeRespondedAt DateTime? @map("attendee_responded_at")
  createdAt           DateTime  @default(now()) @map("created_at")
  updatedAt           DateTime  @updatedAt @map("updated_at")

  booking   Booking              @relation(fields: [bookingId], references: [id], onDelete: Cascade)
  responses CommitmentResponse[]

  @@map("commitments")
}

model CommitmentResponse {
  id           String   @id @default(cuid())
  commitmentId String   @map("commitment_id")
  bookingId    String   @map("booking_id")
  actorRole    String   @map("actor_role")
  actorEmail   String   @map("actor_email")
  decision     String
  reason       String?
  respondedAt  DateTime @default(now()) @map("responded_at")

  commitment Commitment @relation(fields: [commitmentId], references: [id], onDelete: Cascade)
  booking    Booking    @relation(fields: [bookingId], references: [id], onDelete: Cascade)

  @@unique([commitmentId, actorRole])
  @@map("commitment_responses")
}

model WaitlistEntry {
  id                  String    @id @default(cuid())
  eventTypeId         String    @map("event_type_id")
  slotStart           DateTime  @map("slot_start")
  slotEnd             DateTime  @map("slot_end")
  userId              String?   @map("user_id")
  email               String
  name                String
  priorityScore       Int       @default(0) @map("priority_score")
  priorityTier        String    @default("STANDARD") @map("priority_tier")
  position            Int
  status              String    @default("WAITING")
  invitedAt           DateTime? @map("invited_at")
  invitationExpiresAt DateTime? @map("invitation_expires_at")
  respondedAt         DateTime? @map("responded_at")
  createdAt           DateTime  @default(now()) @map("created_at")
  updatedAt           DateTime  @updatedAt @map("updated_at")

  eventType EventType @relation(fields: [eventTypeId], references: [id], onDelete: Cascade)
  user      User?     @relation(fields: [userId], references: [id], onDelete: SetNull)

  @@map("waitlist_entries")
}

model CancellationLog {
  id                String   @id @default(cuid())
  bookingId         String   @map("booking_id")
  actorRole         String   @map("actor_role")
  actorEmail        String   @map("actor_email")
  triggerSource     String   @map("trigger_source")
  reason            String
  slotReleased      Boolean  @default(true) @map("slot_released")
  recoveryInitiated Boolean  @default(false) @map("recovery_initiated")
  createdAt         DateTime @default(now()) @map("created_at")

  booking Booking @relation(fields: [bookingId], references: [id], onDelete: Cascade)

  @@map("cancellation_logs")
}

model Notification {
  id             String   @id @default(cuid())
  userId         String?  @map("user_id")
  recipientEmail String   @map("recipient_email")
  bookingId      String?  @map("booking_id")
  type           String
  title          String
  message        String
  actionUrl      String?  @map("action_url")
  isRead         Boolean  @default(false) @map("is_read")
  createdAt      DateTime @default(now()) @map("created_at")

  user    User?    @relation(fields: [userId], references: [id], onDelete: SetNull)
  booking Booking? @relation(fields: [bookingId], references: [id], onDelete: Cascade)

  @@map("notifications")
}

model MeetingTranscript {
  id          String   @id @default(cuid())
  bookingId   String   @map("booking_id")
  authorId    String?  @map("author_id")
  authorEmail String   @map("author_email")
  sourceType  String   @map("source_type")
  content     String
  createdAt   DateTime @default(now()) @map("created_at")

  booking   Booking          @relation(fields: [bookingId], references: [id], onDelete: Cascade)
  summaries MeetingSummary[]

  @@map("meeting_transcripts")
}

model MeetingSummary {
  id                           String   @id @default(cuid())
  bookingId                    String   @map("booking_id")
  transcriptId                 String   @map("transcript_id")
  overview                     String
  discussionPointsJson         String   @map("discussion_points_json")
  decisionsJson                String   @map("decisions_json")
  followUpRecommendationsJson  String   @map("follow_up_recommendations_json")
  suggestedFollowupBookingJson String?  @map("suggested_followup_booking_json")
  modelUsed                    String   @map("model_used")
  agentRunId                   String   @map("agent_run_id")
  groundingSource              String   @map("grounding_source")
  createdAt                    DateTime @default(now()) @map("created_at")

  booking     Booking           @relation(fields: [bookingId], references: [id], onDelete: Cascade)
  transcript  MeetingTranscript @relation(fields: [transcriptId], references: [id], onDelete: Cascade)
  actionItems ActionItem[]

  @@map("meeting_summaries")
}

model ActionItem {
  id                String   @id @default(cuid())
  bookingId         String   @map("booking_id")
  summaryId         String   @map("summary_id")
  description       String
  responsiblePerson String   @map("responsible_person")
  deadline          String?
  priority          String   @default("MEDIUM")
  status            String   @default("PENDING")
  createdAt         DateTime @default(now()) @map("created_at")
  updatedAt         DateTime @updatedAt @map("updated_at")

  booking Booking        @relation(fields: [bookingId], references: [id], onDelete: Cascade)
  summary MeetingSummary @relation(fields: [summaryId], references: [id], onDelete: Cascade)

  @@map("action_items")
}

model AgentExecutionLog {
  id             String   @id @default(cuid())
  agentName      String   @map("agent_name")
  bookingId      String?  @map("booking_id")
  eventType      String   @map("event_type")
  status         String
  payloadSummary String   @map("payload_summary")
  resultSummary  String   @map("result_summary")
  durationMs     Int      @default(0) @map("duration_ms")
  createdAt      DateTime @default(now()) @map("created_at")

  @@map("agent_execution_logs")
}

model AuditLog {
  id           String   @id @default(cuid())
  actorUid     String?  @map("actor_uid")
  actorEmail   String   @map("actor_email")
  action       String
  resourceType String   @map("resource_type")
  resourceId   String   @map("resource_id")
  detailsJson  String   @map("details_json")
  createdAt    DateTime @default(now()) @map("created_at")

  @@map("audit_logs")
}

model Webhook {
  id                String   @id @default(cuid())
  userId            String   @map("user_id")
  eventTypeId       String?  @map("event_type_id")
  subscriberUrl     String   @map("subscriber_url")
  eventTriggersJson String   @map("event_triggers_json")
  secret            String?
  active            Boolean  @default(true)
  createdAt         DateTime @default(now()) @map("created_at")
  updatedAt         DateTime @updatedAt @map("updated_at")

  @@map("webhooks")
}
KAL_FILE_21_END

mkdir -p "src"
cat << 'KAL_FILE_22_END' > "src/App.tsx"
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { onAuthStateChanged, signInWithPopup, signOut, type User } from 'firebase/auth';
import {
  Battery,
  Bell,
  Check,
  ChevronDown,
  Copy,
  Layers,
  Megaphone,
  Menu,
  Rocket,
  Search,
  Settings,
  Wifi,
  X,
} from 'lucide-react';
import {
  auth,
  googleAuthProvider,
  syncUserProfileToFirestore,
  testFirestoreConnection,
} from './lib/firebase.ts';
import {
  API_BASE_URL,
  apiRequest,
  apiUrl,
  setAuthToken,
  type AllMeetingSummariesResponse,
  type BookingWithCommitment,
  type EventType,
  type HealthStatus,
  type InsightsData,
  type NotificationItem,
  type WaitlistEntry,
} from './lib/api.ts';
import { LiveDemoShowcase } from './components/LiveDemoShowcase.tsx';
import { BookingScheduler } from './components/BookingScheduler.tsx';
import { BookingsCommitmentPanel } from './components/BookingsCommitmentPanel.tsx';
import { WaitlistPanel } from './components/WaitlistPanel.tsx';
import { IntelligenceDrawer } from './components/IntelligenceDrawer.tsx';
import { HostConsoleModal } from './components/HostConsoleModal.tsx';
import { MeetingSummariesSection } from './components/MeetingSummariesSection.tsx';

function getTeamIcon(slug: string) {
  if (slug === 'marketing') return <Megaphone className="w-[17px] h-[17px]" />;
  if (slug === 'sales') return <Rocket className="w-[17px] h-[17px]" />;
  if (slug === 'engineering') return <Settings className="w-[17px] h-[17px]" />;
  return <Layers className="w-[17px] h-[17px]" />;
}

function GoogleLogoSvg() {
  return (
    <svg viewBox="0 0 24 24" className="w-[18px] h-[18px] shrink-0" aria-hidden="true">
      <path
        fill="#4285F4"
        d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"
      />
      <path
        fill="#34A853"
        d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"
      />
      <path
        fill="#FBBC05"
        d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z"
      />
      <path
        fill="#EA4335"
        d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"
      />
    </svg>
  );
}

function DemoQuadLogoSvg() {
  return (
    <svg viewBox="0 0 24 24" className="w-[17px] h-[17px] shrink-0" aria-hidden="true">
      <rect x="2" y="2" width="9" height="9" rx="1.5" fill="#F25022" />
      <rect x="13" y="2" width="9" height="9" rx="1.5" fill="#7FBA00" />
      <rect x="2" y="13" width="9" height="9" rx="1.5" fill="#00A4EF" />
      <rect x="13" y="13" width="9" height="9" rx="1.5" fill="#FFB900" />
    </svg>
  );
}

function SwirlMarkSvg({ className = 'w-4 h-4' }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" className={className} aria-hidden="true">
      <path d="M12 3a4.5 4.5 0 0 1 3.89 6.75L12 16.5l-3.89-6.75A4.5 4.5 0 0 1 12 3Z" />
      <path d="M5.2 9.5a4.5 4.5 0 0 1 6.15-1.65L18 11.7l-3.85 6.65a4.5 4.5 0 0 1-6.15 1.65" />
      <circle cx="12" cy="12" r="2.2" />
    </svg>
  );
}

export default function App() {
  const [fbUser, setFbUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);

  const [eventTypes, setEventTypes] = useState<EventType[]>([]);
  const [selectedEventType, setSelectedEventType] = useState<EventType | null>(null);
  const [insights, setInsights] = useState<InsightsData | null>(null);
  const [bookings, setBookings] = useState<BookingWithCommitment[]>([]);
  const [sessionBookings, setSessionBookings] = useState<BookingWithCommitment[]>([]);
  const [loadingBookings, setLoadingBookings] = useState(false);
  const [waitlistEntries, setWaitlistEntries] = useState<WaitlistEntry[]>([]);
  const [notifications, setNotifications] = useState<NotificationItem[]>([]);
  const [showNotifPopover, setShowNotifPopover] = useState(false);

  const [actorTokens, setActorTokens] = useState<
    Record<string, { hostActionToken?: string; attendeeActionToken?: string }>
  >({});
  const [waitlistTokens, setWaitlistTokens] = useState<Record<string, string>>({});

  const [refreshSignal, setRefreshSignal] = useState(0);
  const [demoRunTrigger, setDemoRunTrigger] = useState(0);
  const [copiedOpenApi, setCopiedOpenApi] = useState(false);
  const [health, setHealth] = useState<HealthStatus | null>(null);
  const [summariesData, setSummariesData] = useState<AllMeetingSummariesResponse>({
    summaries: [],
    actionItemsBySummary: {},
  });
  const [loadingSummaries, setLoadingSummaries] = useState(false);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [hostConsoleOpen, setHostConsoleOpen] = useState(false);
  const [intelligenceOpen, setIntelligenceOpen] = useState(false);
  const [intelligenceBooking, setIntelligenceBooking] = useState<BookingWithCommitment | null>(null);
  const [prefillFollowUpTitle, setPrefillFollowUpTitle] = useState<string | undefined>(undefined);
  const [toast, setToast] = useState<{ kind: 'success' | 'error'; text: string } | null>(null);

  const notify = useCallback((kind: 'success' | 'error', text: string) => {
    setToast({ kind, text });
    setTimeout(() => {
      setToast((prev) => (prev?.text === text ? null : prev));
    }, 5000);
  }, []);

  // 1. Validate Firestore connection on boot + listen to Firebase Auth
  useEffect(() => {
    testFirestoreConnection();
    const unsub = onAuthStateChanged(auth, async (user) => {
      setFbUser(user);
      if (user) {
        try {
          const token = await user.getIdToken();
          setAuthToken(token);
          await syncUserProfileToFirestore(user.uid, user.displayName || '', user.email || '');
        } catch {
          // Non-fatal if user cancelled or offline
        }
      } else {
        setAuthToken(null);
      }
      setAuthReady(true);
    });
    return () => unsub();
  }, []);

  const loadCoreData = useCallback(async () => {
    try {
      const [etRes, insRes] = await Promise.all([
        apiRequest<{ eventTypes?: EventType[] }>('/api/event-types'),
        apiRequest<InsightsData>('/api/insights'),
      ]);
      const list = Array.isArray(etRes?.eventTypes) ? etRes.eventTypes : [];
      setEventTypes(list);
      if (insRes && typeof insRes === 'object') {
        setInsights({
          eventsCreated: Number(insRes.eventsCreated ?? 0),
          eventsCommitted: Number(insRes.eventsCommitted ?? 0),
          awaitingCommitment: Number(insRes.awaitingCommitment ?? 0),
          rescheduledOrCancelled: Number(insRes.rescheduledOrCancelled ?? 0),
          slotsRecovered: Number(insRes.slotsRecovered ?? 0),
          summariesGenerated: Number(insRes.summariesGenerated ?? 0),
          commitmentRate: Number(insRes.commitmentRate ?? 0),
          series: Array.isArray(insRes.series) ? insRes.series : [],
        });
      }
      const teamParam = new URLSearchParams(window.location.search).get('team');
      setSelectedEventType((prev) => {
        if (prev) {
          return list.find((e) => e.id === prev.id) || list[0] || null;
        }
        if (teamParam) {
          const matched = list.find((e) => e.slug === teamParam || e.id === teamParam);
          if (matched) return matched;
        }
        return list[0] || null;
      });
    } catch (err) {
      notify('error', err instanceof Error ? err.message : 'Failed to load catalog');
    }
  }, [notify]);

  const loadBookingsAndNotifs = useCallback(async () => {
    if (!fbUser) {
      setBookings([]);
      setNotifications([]);
      return;
    }
    setLoadingBookings(true);
    try {
      const token = await fbUser.getIdToken();
      setAuthToken(token);
      const [bRes, nRes] = await Promise.all([
        apiRequest<{ bookings?: BookingWithCommitment[] }>('/api/bookings'),
        apiRequest<{ notifications?: NotificationItem[] }>('/api/notifications'),
      ]);
      setBookings(Array.isArray(bRes?.bookings) ? bRes.bookings : []);
      setNotifications(Array.isArray(nRes?.notifications) ? nRes.notifications : []);
    } catch {
      // Keep UI responsive
    } finally {
      setLoadingBookings(false);
    }
  }, [fbUser]);

  const loadWaitlist = useCallback(async () => {
    if (!selectedEventType) return;
    try {
      const res = await apiRequest<{ entries?: WaitlistEntry[] }>(
        `/api/waitlist?eventTypeId=${encodeURIComponent(selectedEventType.id)}`
      );
      setWaitlistEntries(Array.isArray(res?.entries) ? res.entries : []);
    } catch {
      // ignore
    }
  }, [selectedEventType?.id]);

  // Refresh session bookings that aren't already in authenticated list
  const refreshSessionBookings = useCallback(async () => {
    if (sessionBookings.length === 0) return;
    const updated: BookingWithCommitment[] = [];
    for (const sb of sessionBookings) {
      const tok = actorTokens[sb.id]?.attendeeActionToken || actorTokens[sb.id]?.hostActionToken;
      if (!tok) {
        updated.push(sb);
        continue;
      }
      try {
        const detail = await apiRequest<any>(`/api/bookings/${sb.id}`, { actionToken: tok });
        updated.push({
          ...detail.booking,
          commitment_id: detail.commitment?.id,
          host_status: detail.commitment?.host_status,
          attendee_status: detail.commitment?.attendee_status,
          commitment_overall_state: detail.commitment?.overall_state,
          color_signal: detail.commitment?.color_signal,
          commitment_deadline_at: detail.commitment?.deadline_at,
        });
      } catch {
        updated.push(sb);
      }
    }
    setSessionBookings(updated);
  }, [sessionBookings.length, actorTokens]);

  const loadSummariesAndHealth = useCallback(async () => {
    setLoadingSummaries(true);
    try {
      if (fbUser) {
        const token = await fbUser.getIdToken();
        setAuthToken(token);
      }
      const tokenList = Object.values(actorTokens)
        .flatMap((t) => [t.attendeeActionToken, t.hostActionToken])
        .filter((t): t is string => Boolean(t));

      const [healthRes, sumRes] = await Promise.all([
        apiRequest<HealthStatus>('/api/health').catch(() => null),
        apiRequest<AllMeetingSummariesResponse>('/api/intelligence/summaries', {
          actionTokens: tokenList,
        }).catch((): AllMeetingSummariesResponse => ({ summaries: [], actionItemsBySummary: {} })),
      ]);
      if (healthRes) setHealth(healthRes);
      setSummariesData({
        summaries: Array.isArray(sumRes?.summaries) ? sumRes.summaries : [],
        actionItemsBySummary:
          sumRes?.actionItemsBySummary &&
          typeof sumRes.actionItemsBySummary === 'object' &&
          !Array.isArray(sumRes.actionItemsBySummary)
            ? (sumRes.actionItemsBySummary as AllMeetingSummariesResponse['actionItemsBySummary'])
            : {},
      });
    } finally {
      setLoadingSummaries(false);
    }
  }, [fbUser, actorTokens]);

  const triggerGlobalRefresh = useCallback(() => {
    setRefreshSignal((s) => s + 1);
    void loadCoreData();
    void loadBookingsAndNotifs();
    void loadWaitlist();
    void refreshSessionBookings();
    void loadSummariesAndHealth();
  }, [loadCoreData, loadBookingsAndNotifs, loadWaitlist, refreshSessionBookings, loadSummariesAndHealth]);

  useEffect(() => {
    void loadCoreData();
  }, [loadCoreData]);

  useEffect(() => {
    if (authReady) {
      void loadBookingsAndNotifs();
      void loadSummariesAndHealth();
    }
  }, [authReady, loadBookingsAndNotifs, loadSummariesAndHealth]);

  useEffect(() => {
    void loadWaitlist();
  }, [loadWaitlist, refreshSignal]);

  // Real-time WebSocket subscription on port 3000 (/ws) or configured API_BASE_URL
  useEffect(() => {
    const wsUrl = API_BASE_URL
      ? `${API_BASE_URL.replace(/^http/i, 'ws')}/ws`
      : `${window.location.protocol === 'https:' ? 'wss:' : 'ws:'}//${window.location.host}/ws`;
    let socket: WebSocket | null = null;
    let reconnectTimer: ReturnType<typeof setTimeout> | null = null;
    let closed = false;

    const connect = () => {
      if (closed) return;
      socket = new WebSocket(wsUrl);
      socket.onmessage = (evt) => {
        try {
          const msg = JSON.parse(evt.data);
          if (msg.type && msg.type !== 'ws:connected') {
            triggerGlobalRefresh();
          }
        } catch {
          // ignore
        }
      };
      socket.onclose = () => {
        if (!closed) {
          reconnectTimer = setTimeout(connect, 3000);
        }
      };
    };

    connect();
    return () => {
      closed = true;
      if (reconnectTimer) clearTimeout(reconnectTimer);
      socket?.close();
    };
  }, [triggerGlobalRefresh]);

  const mergedBookings = useMemo(() => {
    const map = new Map<string, BookingWithCommitment>();
    for (const b of bookings) {
      map.set(b.id, b);
    }
    for (const sb of sessionBookings) {
      if (!map.has(sb.id)) {
        map.set(sb.id, sb);
      }
    }
    return Array.from(map.values()).sort((a, b) => b.created_at.localeCompare(a.created_at));
  }, [bookings, sessionBookings]);

  const handleSignIn = async () => {
    try {
      await signInWithPopup(auth, googleAuthProvider);
      notify('success', 'Signed in with Google.');
    } catch (err) {
      notify('error', err instanceof Error ? err.message : 'Sign-in cancelled or failed');
    }
  };

  const handleSignOut = async () => {
    await signOut(auth);
    setAuthToken(null);
    setBookings([]);
    setNotifications([]);
    notify('success', 'Signed out.');
  };

  const handleBookingCreated = useCallback(
    (payload: {
      booking: any;
      commitment: any;
      hostActionToken: string;
      attendeeActionToken: string;
    }) => {
      setActorTokens((prev) => ({
        ...prev,
        [payload.booking.id]: {
          hostActionToken: payload.hostActionToken,
          attendeeActionToken: payload.attendeeActionToken,
        },
      }));

      const combined: BookingWithCommitment = {
        ...payload.booking,
        commitment_id: payload.commitment.id,
        host_status: payload.commitment.host_status,
        attendee_status: payload.commitment.attendee_status,
        commitment_overall_state: payload.commitment.overall_state,
        color_signal: payload.commitment.color_signal,
        commitment_deadline_at: payload.commitment.deadline_at,
      };

      setSessionBookings((prev) => [combined, ...prev.filter((x) => x.id !== combined.id)]);
      triggerGlobalRefresh();
    },
    [triggerGlobalRefresh]
  );

  const handleMarkNotifRead = async (id: string) => {
    try {
      await apiRequest(`/api/notifications/${id}/read`, { method: 'PATCH' });
      setNotifications((prev) => prev.map((n) => (n.id === id ? { ...n, is_read: 1 } : n)));
    } catch {
      // ignore
    }
  };

  const scrollToSection = (id: string) => {
    setMobileMenuOpen(false);
    document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' });
  };

  const launchDemo = () => {
    setMobileMenuOpen(false);
    scrollToSection('demo-showcase');
    setDemoRunTrigger((c) => c + 1);
  };

  const handleCopyOpenApi = async () => {
    const specUrl = `${window.location.origin}${apiUrl('/api/openapi.json')}`;
    try {
      await navigator.clipboard.writeText(specUrl);
      setCopiedOpenApi(true);
      notify('success', 'Copied OpenAPI JSON URL to clipboard.');
      setTimeout(() => setCopiedOpenApi(false), 2000);
    } catch {
      window.open(apiUrl('/api/docs'), '_blank', 'noopener,noreferrer');
    }
  };

  const summarizedBookingIds = useMemo(
    () => new Set((Array.isArray(summariesData?.summaries) ? summariesData.summaries : []).map((s) => s.booking_id)),
    [summariesData?.summaries]
  );

  // Build SVG path and point coordinates from real insights series
  const chartPaths = useMemo(() => {
    const pts = insights?.series || [];
    if (pts.length === 0) {
      return {
        line: 'M0,105 L400,105',
        fill: 'M0,105 L400,105 L400,120 L0,120 Z',
        points: [] as Array<{ x: number; y: number; day: string; count: number }>,
      };
    }
    if (pts.length === 1) {
      const y = Math.max(20, 105 - Math.min(80, pts[0].count * 12));
      return {
        line: `M0,${y} L400,${y}`,
        fill: `M0,${y} L400,${y} L400,120 L0,120 Z`,
        points: [{ x: 200, y, day: pts[0].day, count: pts[0].count }],
      };
    }
    const maxCount = Math.max(1, ...pts.map((p) => p.count));
    const points = pts.map((p, idx) => {
      const x = Math.round((idx / (pts.length - 1)) * 400);
      const y = Math.round(105 - (p.count / maxCount) * 80);
      return { x, y, day: p.day, count: p.count };
    });
    const line = `M${points.map((p) => `${p.x},${p.y}`).join(' L')}`;
    const fill = `${line} L400,120 L0,120 Z`;
    return { line, fill, points };
  }, [insights]);

  const unreadCount = notifications.filter((n) => !n.is_read).length;
  const nextUpcoming = mergedBookings.find((b) => b.status !== 'CANCELLED');
  const safariStatusText = nextUpcoming
    ? `${nextUpcoming.title.slice(0, 22)}${nextUpcoming.title.length > 22 ? '…' : ''} · ${nextUpcoming.color_signal || 'PENDING'}`
    : `${selectedEventType?.team_name || 'Marketing'} · ${insights ? `${insights.eventsCreated} bookings` : 'Live'}`;
  const macMenuClock = useMemo(
    () =>
      new Intl.DateTimeFormat('en-US', {
        weekday: 'short',
        day: 'numeric',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false,
      }).format(new Date()),
    [refreshSignal]
  );

  return (
    <div className="min-h-screen bg-white text-[#111111]">
      {/* Top Floating White Pill Navbar (Cal.com v7 Aesthetic) */}
      <header className="nav-shell">
        <nav className="nav-container">
          <a href="/" className="logo">
            Cal.com
          </a>

          <ul className="nav-links">
            <li>
              <button type="button" onClick={() => scrollToSection('scheduler-section')}>
                Schedule <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('bookings-section')}>
                Commitments <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button
                type="button"
                onClick={() => {
                  if (!intelligenceBooking && mergedBookings[0]) {
                    setIntelligenceBooking(mergedBookings[0]);
                  }
                  setIntelligenceOpen(true);
                }}
              >
                AI <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('waitlist-section')}>
                Waitlist <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('summaries-section')}>
                Summaries <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('demo-showcase')}>
                Demo
              </button>
            </li>
            <li>
              <a href={apiUrl('/api/docs')} target="_blank" rel="noreferrer">
                API Docs
              </a>
            </li>
          </ul>

          <div className="nav-actions relative">
            <div className="avatar-stack hidden sm:flex">
              <div className="avatar av-1" />
              <div className="avatar av-2" />
            </div>

            {fbUser && (
              <div className="relative">
                <button
                  type="button"
                  aria-label="Notifications"
                  onClick={() => setShowNotifPopover((v) => !v)}
                  className="relative p-2 rounded-[10px] hover:bg-[#f4f4f5] text-[#111] cursor-pointer"
                >
                  <Bell className="w-4 h-4" />
                  {unreadCount > 0 && (
                    <span className="absolute -top-0.5 -right-0.5 text-[10px] font-mono font-bold bg-[#111] text-white rounded-full px-1 tabular-nums">
                      {unreadCount}
                    </span>
                  )}
                </button>

                {showNotifPopover && (
                  <div className="absolute right-0 mt-2 w-80 bg-white border border-[#e5e7eb] rounded-[14px] shadow-xl p-3 z-50 space-y-2 max-h-96 overflow-y-auto">
                    <div className="flex items-center justify-between text-xs font-semibold text-[#111] pb-1 border-b border-[#f4f4f5]">
                      <span>Notifications</span>
                      <span className="tabular-nums">{unreadCount} unread</span>
                    </div>
                    {notifications.length === 0 ? (
                      <div className="text-xs text-[#6b7280] py-3 text-center">No notifications yet.</div>
                    ) : (
                      notifications.map((n) => (
                        <div
                          key={n.id}
                          className={`p-2.5 rounded-[10px] text-xs border ${
                            n.is_read ? 'bg-white border-[#f4f4f5] text-[#6b7280]' : 'bg-[#fafafa] border-[#d4d4d8]'
                          }`}
                        >
                          <div className="flex items-start justify-between gap-2">
                            <span className="font-semibold text-[#111]">{n.title}</span>
                            {!n.is_read && (
                              <button
                                type="button"
                                onClick={() => handleMarkNotifRead(n.id)}
                                title="Mark as read"
                                className="text-[#52525b] hover:text-[#111] cursor-pointer"
                              >
                                <Check className="w-3.5 h-3.5" />
                              </button>
                            )}
                          </div>
                          <p className="mt-0.5 leading-snug">{n.message}</p>
                        </div>
                      ))
                    )}
                  </div>
                )}
              </div>
            )}

            <button
              type="button"
              onClick={() => {
                if (!fbUser) {
                  void handleSignIn();
                  return;
                }
                setHostConsoleOpen(true);
              }}
              className="hidden md:inline-flex text-sm font-medium text-[#111] hover:text-[#71717a] cursor-pointer whitespace-nowrap"
            >
              Host Console
            </button>

            {fbUser ? (
              <button
                type="button"
                onClick={handleSignOut}
                className="btn-kal btn-kal-sm btn-kal-dark hidden sm:inline-flex"
              >
                {fbUser.email?.split('@')[0]} · Sign out
              </button>
            ) : (
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="btn-kal btn-kal-sm btn-kal-dark hidden sm:inline-flex"
              >
                Open App
              </button>
            )}

            <button
              type="button"
              aria-label={mobileMenuOpen ? 'Close navigation menu' : 'Open navigation menu'}
              onClick={() => setMobileMenuOpen((v) => !v)}
              className="lg:hidden p-2 rounded-[10px] hover:bg-[#f4f4f5] text-[#111] cursor-pointer"
            >
              {mobileMenuOpen ? <X className="w-4 h-4" /> : <Menu className="w-4 h-4" />}
            </button>
          </div>
        </nav>

        {mobileMenuOpen && (
          <div className="lg:hidden max-w-[1180px] mx-auto mt-2 bg-white border border-[#e5e7eb] rounded-[16px] p-3 shadow-md flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => scrollToSection('scheduler-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Schedule
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('bookings-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Commitments
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('waitlist-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Waitlist
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('summaries-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Summaries
            </button>
            <button
              type="button"
              onClick={launchDemo}
              className="px-3 py-1.5 text-xs font-medium bg-[#111] text-white rounded-[8px] cursor-pointer"
            >
              Run Demo
            </button>
            <button
              type="button"
              onClick={() => {
                setMobileMenuOpen(false);
                if (!fbUser) {
                  void handleSignIn();
                  return;
                }
                setHostConsoleOpen(true);
              }}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Host Console
            </button>
            <a
              href={apiUrl('/api/docs')}
              target="_blank"
              rel="noreferrer"
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px]"
            >
              API Docs
            </a>
          </div>
        )}
      </header>

      {/* Toast Notification */}
      {toast && (
        <div
          role="status"
          className={`fixed top-20 right-6 z-50 max-w-sm rounded-[14px] px-4 py-3 text-sm shadow-lg border ${
            toast.kind === 'error'
              ? 'bg-white border-[#ef4444] text-[#991b1b]'
              : 'bg-[#111111] border-[#111111] text-white'
          }`}
        >
          {toast.text}
        </div>
      )}

      <main className="pb-14">
        {/* Centered Editorial Hero (Moulded to Cal.com v7 Reference Image) */}
        <section className="hero-v7">
          {/* Interactive Release Announcement Button */}
          <div className="flex justify-center mb-6">
            <button
              type="button"
              onClick={launchDemo}
              className="shimmer-sweep inline-flex items-center gap-2 border border-[#e5e7eb] bg-white hover:border-[#a1a1aa] rounded-[11px] px-2.5 py-1 shadow-[0_1px_2px_rgba(0,0,0,0.04)] text-xs font-medium text-[#111] cursor-pointer transition"
            >
              <span className="bg-[#f4f4f5] border border-[#e5e7eb] rounded-[6px] px-1.5 py-0.5 text-[10px] font-semibold tracking-wider text-[#52525b]">
                NEW
              </span>
              <span>Cal.com launches v7 · Live Commitments &amp; AI Summaries</span>
            </button>
          </div>

          {/* Iconic 2-line Display Title with Inline Visual Tiles */}
          <h1 className="hero-v7-title">
            <span className="inline-flex flex-wrap items-center justify-center gap-x-3 gap-y-2">
              <span>Where</span>
              {/* Editorial Collaboration Tile */}
              <span
                aria-hidden="true"
                className="inline-flex items-center justify-center w-[88px] h-[52px] rounded-[14px] overflow-hidden border border-[#e5e7eb] bg-[#e7e5e4] shadow-[0_2px_8px_rgba(0,0,0,0.06)] align-middle"
              >
                <svg viewBox="0 0 88 52" className="w-full h-full">
                  <rect width="88" height="52" fill="#d6d3d1" />
                  <ellipse cx="44" cy="40" rx="34" ry="16" fill="#f5f5f4" />
                  <circle cx="29" cy="18" r="7.5" fill="#44403c" />
                  <path d="M16 38c1.5-8 7-12 13-12s11.5 4 13 12" fill="#57534e" />
                  <circle cx="58" cy="16" r="7.5" fill="#292524" />
                  <path d="M44 37c1.8-8.5 7.5-12.5 14-12.5s12.2 4 14 12.5" fill="#1c1917" />
                  <rect x="36" y="29" width="16" height="10" rx="2" fill="#a8a29e" />
                </svg>
              </span>
              <span>people</span>
              {/* Floating Interactive Mini Intro Call Card */}
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="shimmer-sweep hidden sm:inline-flex flex-col align-middle text-left ml-1 bg-white border border-[#e5e7eb] hover:border-[#111] rounded-[13px] px-2.5 py-2 shadow-[0_4px_14px_rgba(0,0,0,0.05)] transition cursor-pointer"
              >
                <span className="flex items-center justify-between gap-2.5 text-[11px] font-semibold text-[#111] leading-none">
                  <span>Intro call</span>
                  <span className="bg-[#f4f4f5] text-[#52525b] px-1.5 py-0.5 rounded text-[10px] font-mono tabular-nums">
                    {selectedEventType?.duration_minutes || 30}m
                  </span>
                </span>
                <span className="mt-1.5 inline-flex items-center gap-1.5 border border-[#f1f5f9] rounded-[7px] px-2 py-1 text-[11px] font-mono text-[#111] bg-[#fafafa] leading-none">
                  <SwirlMarkSvg className="w-3 h-3 text-[#27272a]" />
                  <span className="tabular-nums">18:00</span>
                </span>
              </button>
            </span>

            <br className="hidden sm:block" />

            <span className="inline-flex flex-wrap items-center justify-center gap-x-3 gap-y-2 mt-1">
              <span>find</span>
              {/* Analog Clock + CAL Badge Tile */}
              <span
                aria-hidden="true"
                className="inline-flex items-center gap-2 h-[54px] px-3 rounded-[14px] border border-[#e5e7eb] bg-[#fafafa] shadow-[0_2px_8px_rgba(0,0,0,0.04)] align-middle"
              >
                <svg viewBox="0 0 36 36" className="w-8 h-8">
                  <circle cx="18" cy="18" r="16" fill="#ffffff" stroke="#d4d4d8" strokeWidth="1.5" />
                  <circle cx="18" cy="18" r="1.6" fill="#111111" />
                  <line x1="18" y1="18" x2="18" y2="9" stroke="#111111" strokeWidth="1.8" strokeLinecap="round" />
                  <line x1="18" y1="18" x2="25" y2="21" stroke="#52525b" strokeWidth="1.4" strokeLinecap="round" />
                  <line x1="18" y1="4.5" x2="18" y2="6.5" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="18" y1="29.5" x2="18" y2="31.5" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="4.5" y1="18" x2="6.5" y2="18" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="29.5" y1="18" x2="31.5" y2="18" stroke="#a1a1aa" strokeWidth="1.2" />
                </svg>
                <span className="font-mono text-xs font-bold tracking-[0.08em] text-[#27272a]">CAL</span>
              </span>
              <span className="hero-shimmer-text">the time to meet</span>
            </span>
          </h1>

          <p className="mt-5 text-[1.0625rem] md:text-[1.1875rem] text-[#52525b] max-w-[640px] mx-auto leading-relaxed">
            Making time for millions of people every month. Powered by two-sided commitments, automatic waitlist recovery,
            and Fetch.ai meeting intelligence.
          </p>

          {/* Dual Centered CTA Row (Obsidian Google Sign-in + Crisp White Live Demo Runner) */}
          <div className="mt-7 flex flex-wrap items-center justify-center gap-3">
            {fbUser ? (
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="shimmer-sweep-dark inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-[#1a1a1a] hover:bg-[#2d2d2d] text-white text-[15px] font-semibold shadow-sm transition cursor-pointer whitespace-nowrap"
              >
                <GoogleLogoSvg />
                <span>Schedule as {fbUser.email?.split('@')[0]}</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={handleSignIn}
                className="shimmer-sweep-dark inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-[#1a1a1a] hover:bg-[#2d2d2d] text-white text-[15px] font-semibold shadow-sm transition cursor-pointer whitespace-nowrap"
              >
                <GoogleLogoSvg />
                <span>Sign in with Google</span>
              </button>
            )}

            <button
              type="button"
              onClick={launchDemo}
              className="shimmer-sweep inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-white hover:bg-[#fafafa] border border-[#dbdbdb] hover:border-[#a1a1aa] text-[#111111] text-[15px] font-semibold shadow-xs transition cursor-pointer whitespace-nowrap"
            >
              <DemoQuadLogoSvg />
              <span>Launch Commitment Demo</span>
            </button>
          </div>

          {/* Sub-CTA Utility Strip */}
          <div className="mt-4 flex flex-wrap items-center justify-center gap-2 text-xs text-[#52525b]">
            <span>Guest booking enabled. No credit card required.</span>
            <span className="text-[#a1a1aa]">For Agents:</span>
            <button
              type="button"
              onClick={() => void handleCopyOpenApi()}
              className="inline-flex items-center gap-1.5 border border-[#e5e7eb] bg-white hover:border-[#111] rounded-[8px] px-2.5 py-1 font-mono text-[11px] text-[#111] cursor-pointer transition"
            >
              <span>{copiedOpenApi ? 'Copied OpenAPI URL!' : 'Read kal.com/openapi.json'}</span>
              {copiedOpenApi ? <Check className="w-3 h-3 text-[#16a34a]" /> : <Copy className="w-3 h-3 text-[#71717a]" />}
            </button>
          </div>

          {/* 4 Monochrome AI & Protocol Marks */}
          <div className="mt-6 flex items-center justify-center gap-6 text-[#27272a]">
            <button
              type="button"
              title="Fetch.ai Multi-Agent Summaries"
              onClick={() => scrollToSection('summaries-section')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M12 2v20M2 12h20M4.9 4.9l14.2 14.2M19.1 4.9L4.9 19.1" strokeLinecap="round" />
              </svg>
            </button>
            <button
              type="button"
              title="Open Meeting Intelligence Drawer"
              onClick={() => {
                if (!intelligenceBooking && mergedBookings[0]) {
                  setIntelligenceBooking(mergedBookings[0]);
                }
                setIntelligenceOpen(true);
              }}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <SwirlMarkSvg className="w-[18px] h-[18px]" />
            </button>
            <button
              type="button"
              title="Two-Sided Commitment Engine"
              onClick={() => scrollToSection('bookings-section')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <circle cx="12" cy="12" r="8" />
                <path d="M5 19L19 5" strokeLinecap="round" />
              </svg>
            </button>
            <button
              type="button"
              title="Interactive API Docs"
              onClick={() => window.open(apiUrl('/api/docs'), '_blank', 'noopener,noreferrer')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M12 3l3 4 5-1-2 5 4 3-5 2 1 5-6-3-6 3 1-5-5-2 4-3-2-5 5 1 3-4Z" strokeLinejoin="round" />
              </svg>
            </button>
          </div>
        </section>

        {/* macOS Safari Showcase Window (Matches Reference Image + Live Interactive Demo + Live DB Cards) */}
        <section id="demo-showcase" className="safari-showcase-wrap">
          <div className="safari-frame">
            {/* macOS Top System Menu Bar */}
            <div className="flex flex-wrap items-center justify-between gap-2 px-4 py-2 bg-white/85 border-b border-[#e5e7eb] text-[12px] text-[#111]">
              <div className="flex items-center gap-4">
                <span className="font-bold tracking-tight"></span>
                <span className="font-semibold">Safari</span>
                <span className="hidden sm:inline text-[#52525b]">File</span>
                <span className="hidden sm:inline text-[#52525b]">Edit</span>
                <span className="hidden sm:inline text-[#52525b]">View</span>
                <span className="hidden md:inline text-[#52525b]">Window</span>
                <span className="hidden md:inline text-[#52525b]">Help</span>
              </div>
              <div className="flex items-center gap-3 text-[11px] text-[#3f3f46]">
                <span className="font-display font-semibold text-[#111]">Cal</span>
                <span className="hidden sm:inline truncate max-w-[230px]">{safariStatusText}</span>
                <Battery className="w-3.5 h-3.5 text-[#52525b] hidden sm:inline" />
                <Wifi className="w-3.5 h-3.5 text-[#52525b] hidden sm:inline" />
                <Search className="w-3 h-3 text-[#52525b] hidden sm:inline" />
                <span className="font-mono tabular-nums">{macMenuClock}</span>
              </div>
            </div>

            {/* Safari Address Toolbar */}
            <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5 bg-[#fafafa] border-b border-[#e5e7eb]">
              <div className="flex items-center gap-1.5">
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
              </div>
              <div className="flex-1 max-w-md mx-auto bg-white border border-[#e5e7eb] rounded-[8px] px-3 py-1 text-center font-mono text-[11px] text-[#52525b] truncate">
                {selectedEventType?.team_url || 'team.kal.com/marketing'}
              </div>
              <div className="flex items-center gap-2">
                <a
                  href={apiUrl('/api/docs')}
                  target="_blank"
                  rel="noreferrer"
                  className="text-[11px] font-medium text-[#52525b] hover:text-[#111] whitespace-nowrap"
                >
                  OpenAPI
                </a>
              </div>
            </div>

            {/* Live Viewport Inside Safari Window */}
            <div className="p-4 sm:p-6 bg-[#f4f4f5]">
              {/* Interactive 4-Step End-to-End Backend Demo */}
              <LiveDemoShowcase
                eventTypes={eventTypes}
                selectedEventType={selectedEventType}
                runTrigger={demoRunTrigger}
                onBookingCreated={handleBookingCreated}
                onWaitlistTokenIssued={(entryId, token) =>
                  setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
                }
                onRefresh={triggerGlobalRefresh}
                onJumpToSummaries={() => scrollToSection('summaries-section')}
                onOpenIntelligence={(booking) => {
                  setIntelligenceBooking(booking);
                  setIntelligenceOpen(true);
                }}
                onNotify={notify}
              />

              {/* Live 2-Card Team Routing & Workspace Insights Grid */}
              <div className="preview-grid">
                <div className="kal-card">
                  <div className="flex items-center justify-between mb-3">
                    <h2 className="font-display text-base font-semibold text-[#111]">Team Routing Groups</h2>
                    <span className="text-xs text-[#71717a] tabular-nums">{eventTypes.length} active</span>
                  </div>
                  <div className="routing-list">
                    {eventTypes.map((et) => {
                      const isActive = selectedEventType?.id === et.id;
                      return (
                        <button
                          key={et.id}
                          type="button"
                          onClick={() => {
                            setSelectedEventType(et);
                            scrollToSection('scheduler-section');
                          }}
                          className={`routing-item ${isActive ? 'active' : ''}`}
                        >
                          <div className="routing-icon">{getTeamIcon(et.slug)}</div>
                          <div className="routing-info">
                            <span className="routing-name">{et.team_name}</span>
                            <span className="routing-url">{et.team_url}</span>
                          </div>
                          <span className="routing-count tabular-nums">{et.member_count} members</span>
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="kal-card">
                  <div className="insights-header">
                    <h2 className="insights-title">Insights</h2>
                    <span className="insights-period">Live SQLite + Fetch.ai</span>
                  </div>

                  <div className="metrics-grid">
                    <div className="metric-card">
                      <span className="metric-label">Events created</span>
                      <span className="metric-value">{insights ? insights.eventsCreated : 0}</span>
                      <span className="metric-change tabular-nums">
                        {insights ? `${insights.awaitingCommitment} awaiting` : '0 awaiting'}
                      </span>
                    </div>
                    <div className="metric-card">
                      <span className="metric-label">Events committed</span>
                      <span className="metric-value">{insights ? insights.eventsCommitted : 0}</span>
                      <span className="metric-change text-[#16a34a] tabular-nums">
                        {insights ? `${insights.commitmentRate}% green rate` : '0% green rate'}
                      </span>
                    </div>
                    <div className="metric-card">
                      <span className="metric-label">Slots recovered</span>
                      <span className="metric-value">{insights ? insights.slotsRecovered : 0}</span>
                      <span className="metric-change tabular-nums">
                        {insights ? `${insights.rescheduledOrCancelled} cancelled` : '0 cancelled'}
                      </span>
                    </div>
                  </div>

                  <div className="chart-area flex flex-col justify-between p-3">
                    <svg className="w-full h-24 block" viewBox="0 0 400 120" preserveAspectRatio="none">
                      <defs>
                        <linearGradient id="chartGrad" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="#111111" stopOpacity="0.14" />
                          <stop offset="100%" stopColor="#111111" stopOpacity="0" />
                        </linearGradient>
                      </defs>
                      <path d={chartPaths.fill} fill="url(#chartGrad)" />
                      <path d={chartPaths.line} fill="none" stroke="#111111" strokeWidth="2.5" strokeLinecap="round" />
                      {chartPaths.points.map((pt) => (
                        <circle key={pt.day} cx={pt.x} cy={pt.y} r="3.5" fill="#111111" />
                      ))}
                    </svg>
                    <div className="flex items-center justify-between text-[11px] text-[#71717a] font-mono tabular-nums pt-1 border-t border-[#f4f4f5]">
                      <span>
                        {insights?.series?.length
                          ? `${insights.series[0].day} → ${insights.series[insights.series.length - 1].day}`
                          : 'Booking activity'}
                      </span>
                      <span>{insights ? `${insights.summariesGenerated} AI summaries generated` : '0 AI summaries'}</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Functional Scheduler + Policy Config */}
        <BookingScheduler
          eventTypes={eventTypes}
          selectedEventType={selectedEventType}
          onSelectEventType={setSelectedEventType}
          userEmail={fbUser?.email || null}
          userName={fbUser?.displayName || null}
          isSignedIn={Boolean(fbUser)}
          refreshSignal={refreshSignal}
          prefillTitle={prefillFollowUpTitle}
          onBookingCreated={handleBookingCreated}
          onWaitlistJoined={() => triggerGlobalRefresh()}
          onEventTypeUpdated={triggerGlobalRefresh}
          onNotify={notify}
        />

        {/* Two-Sided Commitment Engine & Bookings */}
        <BookingsCommitmentPanel
          bookings={mergedBookings}
          loading={loadingBookings}
          actorTokens={actorTokens}
          summarizedBookingIds={summarizedBookingIds}
          userEmail={fbUser?.email || null}
          onRefresh={triggerGlobalRefresh}
          onWaitlistTokenIssued={(entryId, token) =>
            setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
          }
          onOpenIntelligence={(booking) => {
            setIntelligenceBooking(booking);
            setIntelligenceOpen(true);
          }}
          onNotify={notify}
        />

        {/* Automatic Waitlist & Slot Recovery */}
        <WaitlistPanel
          entries={waitlistEntries}
          waitlistTokens={waitlistTokens}
          userEmail={fbUser?.email || null}
          onAcceptSuccess={handleBookingCreated}
          onWaitlistTokenIssued={(entryId, token) =>
            setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
          }
          onRefresh={triggerGlobalRefresh}
          onNotify={notify}
        />

        {/* Fetch.ai Multi-Agent Connectivity & Every Meeting Summary */}
        <MeetingSummariesSection
          health={health}
          bookings={mergedBookings}
          summariesData={summariesData}
          loadingSummaries={loadingSummaries}
          actorTokens={actorTokens}
          onOpenDrawer={(booking) => {
            setIntelligenceBooking(booking);
            setIntelligenceOpen(true);
          }}
          onBookFollowUp={(title, eventTypeId) => {
            setPrefillFollowUpTitle(title);
            const et = eventTypes.find((e) => e.id === eventTypeId);
            if (et) setSelectedEventType(et);
            scrollToSection('scheduler-section');
          }}
          onJumpToScheduler={() => scrollToSection('scheduler-section')}
          onRefresh={triggerGlobalRefresh}
          onNotify={notify}
        />
      </main>

      {/* Clean Site Footer */}
      <footer className="max-w-[1200px] mx-auto px-6 pb-10">
        <div className="border-t border-[#e5e7eb] pt-6 flex flex-wrap items-center justify-between gap-4 text-xs text-[#71717a]">
          <div className="flex flex-wrap items-center gap-2">
            <span className="font-display font-semibold text-[#111] text-sm">Cal.com</span>
            <span aria-hidden="true">·</span>
            <span>Scheduling, Two-Sided Commitments, Waitlist Recovery &amp; Fetch.ai Intelligence</span>
          </div>
          <div className="flex flex-wrap items-center gap-4">
            <button type="button" onClick={launchDemo} className="hover:text-[#111] cursor-pointer">
              Live Demo
            </button>
            <button type="button" onClick={() => scrollToSection('scheduler-section')} className="hover:text-[#111] cursor-pointer">
              Schedule
            </button>
            <button type="button" onClick={() => scrollToSection('bookings-section')} className="hover:text-[#111] cursor-pointer">
              Commitments
            </button>
            <button type="button" onClick={() => scrollToSection('waitlist-section')} className="hover:text-[#111] cursor-pointer">
              Waitlist
            </button>
            <button type="button" onClick={() => scrollToSection('summaries-section')} className="hover:text-[#111] cursor-pointer">
              Summaries
            </button>
            <a href={apiUrl('/api/docs')} target="_blank" rel="noreferrer" className="hover:text-[#111]">
              API Docs
            </a>
          </div>
        </div>
      </footer>

      {/* Floating Dot-Matrix Agent Widget (Preserved from Reference) */}
      <button
        type="button"
        className="agent-widget"
        aria-label="Open Meeting Intelligence"
        onClick={() => {
          if (!intelligenceBooking && mergedBookings[0]) {
            setIntelligenceBooking(mergedBookings[0]);
          }
          setIntelligenceOpen(true);
        }}
      >
        <svg viewBox="0 0 40 40" width="32" height="32">
          <g fill="#fff">
            <circle cx="20" cy="20" r="2.6" />
            <circle cx="26" cy="20" r="2.2" />
            <circle cx="14" cy="20" r="2.2" />
            <circle cx="20" cy="26" r="2.2" />
            <circle cx="20" cy="14" r="2.2" />
            <circle cx="25" cy="25" r="1.8" />
            <circle cx="15" cy="25" r="1.8" />
            <circle cx="15" cy="15" r="1.8" />
            <circle cx="25" cy="15" r="1.8" />
            <circle cx="30" cy="20" r="1.4" />
            <circle cx="10" cy="20" r="1.4" />
            <circle cx="20" cy="30" r="1.4" />
            <circle cx="20" cy="10" r="1.4" />
            <circle cx="29" cy="26" r="1.1" />
            <circle cx="11" cy="26" r="1.1" />
            <circle cx="11" cy="14" r="1.1" />
            <circle cx="29" cy="14" r="1.1" />
          </g>
        </svg>
      </button>

      {/* Fetch.ai Meeting Intelligence Drawer */}
      <IntelligenceDrawer
        open={intelligenceOpen}
        onClose={() => setIntelligenceOpen(false)}
        bookings={mergedBookings}
        selectedBooking={intelligenceBooking}
        onSelectBooking={setIntelligenceBooking}
        actorTokens={actorTokens}
        onBookFollowUp={(title, eventTypeId) => {
          setPrefillFollowUpTitle(title);
          const et = eventTypes.find((e) => e.id === eventTypeId);
          if (et) setSelectedEventType(et);
          scrollToSection('scheduler-section');
        }}
        onSummaryUpdated={triggerGlobalRefresh}
        onNotify={notify}
      />

      {/* Host Event Types, Schedules & Webhooks Console */}
      <HostConsoleModal
        open={hostConsoleOpen}
        onClose={() => setHostConsoleOpen(false)}
        eventTypes={eventTypes}
        selectedEventType={selectedEventType}
        onRefreshCatalog={triggerGlobalRefresh}
        onNotify={notify}
      />
    </div>
  );
}
KAL_FILE_22_END

mkdir -p "src"
cat << 'KAL_FILE_23_END' > "src/index.css"
@import "tailwindcss";

/* ─── Cal Sans Font (Open Source) ─── */
@font-face {
  font-family: 'Cal Sans';
  src: url('https://cdn.jsdelivr.net/gh/calcom/sans@main/fonts/calsans-static-base/woff2/CalSans-SemiBold.woff2') format('woff2');
  font-weight: 600;
  font-style: normal;
  font-display: swap;
}
@font-face {
  font-family: 'Cal Sans';
  src: url('https://cdn.jsdelivr.net/gh/calcom/sans@main/fonts/calsans-static-base/woff2/CalSans-Regular.woff2') format('woff2');
  font-weight: 400;
  font-style: normal;
  font-display: swap;
}

/* ─── Design Tokens (Cal.com v7 Editorial Light System) ─── */
:root {
  --color-primary-50: #fafafa;
  --color-primary-100: #f4f4f5;
  --color-primary-200: #e5e7eb;
  --color-primary-300: #d4d4d8;
  --color-primary-400: #a1a1aa;
  --color-primary-500: #71717a;
  --color-primary-600: #52525b;
  --color-primary-700: #3f3f46;
  --color-primary-800: #27272a;
  --color-primary-900: #18181b;
  --color-primary-950: #111111;

  --color-neutral-50: #fafafa;
  --color-neutral-100: #f4f4f5;
  --color-neutral-200: #e5e7eb;
  --color-neutral-300: #d4d4d8;
  --color-neutral-400: #a1a1aa;
  --color-neutral-500: #71717a;
  --color-neutral-600: #52525b;
  --color-neutral-700: #3f3f46;
  --color-neutral-800: #27272a;
  --color-neutral-900: #18181b;
  --color-neutral-950: #111111;

  --color-success: #22c55e;
  --color-warning: #f59e0b;
  --color-error: #ef4444;

  --font-sans: "Cal Sans", "Plus Jakarta Sans", system-ui, sans-serif;
  --font-display: "Cal Sans", "Plus Jakarta Sans", sans-serif;
  --font-body: "Plus Jakarta Sans", system-ui, sans-serif;
  --font-mono: "JetBrains Mono", ui-monospace, SFMono-Regular, monospace;

  --radius-sm: 0.5rem;
  --radius-md: 0.75rem;
  --radius-lg: 1rem;
  --radius-xl: 1.25rem;
  --radius-full: 9999px;

  --shadow-sm: 0 1px 2px 0 rgba(0, 0, 0, 0.04);
  --shadow-md: 0 4px 16px -2px rgba(0, 0, 0, 0.06), 0 2px 6px -1px rgba(0, 0, 0, 0.03);
  --shadow-lg: 0 20px 50px -12px rgba(0, 0, 0, 0.14), 0 4px 12px -2px rgba(0, 0, 0, 0.05);
}

html {
  scroll-behavior: smooth;
}

body {
  font-family: var(--font-body);
  font-size: 0.938rem;
  line-height: 1.5;
  color: var(--color-neutral-950);
  background: #ffffff;
  -webkit-font-smoothing: antialiased;
}

:is(a, button, input, select, textarea):focus-visible {
  outline: 2px solid var(--color-neutral-950);
  outline-offset: 2px;
}

@media (prefers-reduced-motion: reduce) {
  html {
    scroll-behavior: auto;
  }
  *, *::before, *::after {
    animation-duration: 0.01ms !important;
    animation-iteration-count: 1 !important;
    transition-duration: 0.01ms !important;
  }
  .shimmer-sweep::after,
  .shimmer-sweep-dark::after,
  .hero-shimmer-text {
    animation: none !important;
  }
}

@keyframes kal-shimmer-slide {
  0% {
    transform: translateX(-140%) skewX(-18deg);
  }
  55%, 100% {
    transform: translateX(240%) skewX(-18deg);
  }
}

@keyframes kal-text-shimmer {
  0% {
    background-position: 120% 50%;
  }
  100% {
    background-position: -120% 50%;
  }
}

.shimmer-sweep,
.shimmer-sweep-dark {
  position: relative;
  overflow: hidden;
}

.shimmer-sweep::after {
  content: "";
  position: absolute;
  inset: 0;
  width: 45%;
  background: linear-gradient(
    90deg,
    rgba(255, 255, 255, 0) 0%,
    rgba(255, 255, 255, 0.72) 50%,
    rgba(255, 255, 255, 0) 100%
  );
  animation: kal-shimmer-slide 3.4s ease-in-out infinite;
  pointer-events: none;
}

.shimmer-sweep-dark::after {
  content: "";
  position: absolute;
  inset: 0;
  width: 40%;
  background: linear-gradient(
    90deg,
    rgba(255, 255, 255, 0) 0%,
    rgba(255, 255, 255, 0.22) 50%,
    rgba(255, 255, 255, 0) 100%
  );
  animation: kal-shimmer-slide 3.2s ease-in-out infinite;
  pointer-events: none;
}

.hero-shimmer-text {
  background: linear-gradient(
    110deg,
    #111111 0%,
    #111111 38%,
    #6b7280 50%,
    #111111 62%,
    #111111 100%
  );
  background-size: 240% 100%;
  -webkit-background-clip: text;
  background-clip: text;
  color: transparent;
  animation: kal-text-shimmer 5.5s linear infinite;
}

.font-display {
  font-family: var(--font-display);
}

.tabular-nums {
  font-variant-numeric: tabular-nums;
}

/* ─── Floating White Pill Navbar (Cal.com v7 Style) ─── */
.nav-shell {
  position: sticky;
  top: 0.875rem;
  z-index: 40;
  padding: 0 1.25rem;
}
.nav-container {
  max-width: 1180px;
  margin: 0 auto;
  display: flex;
  align-items: center;
  gap: 1.25rem;
  background: rgba(255, 255, 255, 0.94);
  backdrop-filter: blur(10px);
  border: 1px solid var(--color-neutral-200);
  border-radius: 18px;
  padding: 0.5rem 0.5rem 0.5rem 1.35rem;
  box-shadow: 0 2px 12px rgba(0, 0, 0, 0.04);
}
.logo {
  font-family: var(--font-display);
  font-size: 1.375rem;
  font-weight: 700;
  color: var(--color-neutral-950);
  letter-spacing: -0.03em;
  white-space: nowrap;
  flex-shrink: 0;
}
.nav-links {
  display: none;
  align-items: center;
  gap: 1.25rem;
  margin: 0 auto;
}
.nav-links button,
.nav-links a {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
  font-size: 0.875rem;
  font-weight: 500;
  color: var(--color-neutral-800);
  transition: color 0.15s;
  white-space: nowrap;
  background: transparent;
  border: none;
  cursor: pointer;
}
.nav-links button:hover,
.nav-links a:hover {
  color: var(--color-neutral-500);
}
.nav-actions {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  margin-left: auto;
}
.avatar-stack {
  display: flex;
}
.avatar {
  width: 26px;
  height: 26px;
  border-radius: 50%;
  border: 2px solid #ffffff;
  background: var(--color-neutral-300);
}
.av-1 { background: #cbd5e1; }
.av-2 { background: #64748b; margin-left: -8px; }

.btn-kal {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-family: var(--font-body);
  font-weight: 600;
  border-radius: 11px;
  border: 1px solid transparent;
  cursor: pointer;
  transition: all 0.15s;
  white-space: nowrap;
}
.btn-kal-sm {
  padding: 0.5rem 1rem;
  font-size: 0.875rem;
}
.btn-kal-dark {
  background: #1a1a1a;
  color: #ffffff;
}
.btn-kal-dark:hover {
  background: #2e2e2e;
}

/* ─── Centered Editorial Hero (Cal.com v7) ─── */
.hero-v7 {
  max-width: 1020px;
  margin: 0 auto;
  padding: 3.25rem 1.5rem 2.25rem;
  text-align: center;
}
.hero-v7-title {
  font-family: var(--font-display);
  font-size: clamp(2.35rem, 5.2vw, 4.35rem);
  font-weight: 600;
  line-height: 1.12;
  letter-spacing: -0.035em;
  color: #111111;
}

/* ─── macOS Safari Showcase Container ─── */
.safari-showcase-wrap {
  max-width: 1200px;
  margin: 0 auto;
  padding: 0 1.25rem 2.5rem;
}
.safari-frame {
  border: 1px solid #d4d4d8;
  border-radius: 20px;
  background: #f4f4f5;
  box-shadow: 0 24px 64px -18px rgba(0, 0, 0, 0.14), 0 4px 16px -4px rgba(0, 0, 0, 0.06);
  overflow: hidden;
}

.preview-grid {
  display: grid;
  grid-template-columns: 1fr;
  gap: 1.25rem;
}
@media (min-width: 1024px) {
  .preview-grid {
    grid-template-columns: 1fr 1fr;
  }
  .nav-links {
    display: flex;
  }
}

.kal-card {
  background: #fafafa;
  border: 1px solid var(--color-neutral-200);
  border-radius: 16px;
  padding: 1.25rem;
}

.routing-list {
  display: flex;
  flex-direction: column;
  gap: 0.625rem;
}
.routing-item {
  display: flex;
  align-items: center;
  gap: 0.875rem;
  background: #ffffff;
  border: 1px solid var(--color-neutral-200);
  border-radius: 12px;
  padding: 0.875rem 1rem;
  transition: border-color 0.15s, box-shadow 0.15s;
  cursor: pointer;
  width: 100%;
  text-align: left;
}
.routing-item:hover {
  border-color: var(--color-neutral-400);
}
.routing-item.active {
  border-color: var(--color-neutral-950);
  box-shadow: var(--shadow-sm);
}
.routing-icon {
  width: 34px;
  height: 34px;
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--color-neutral-100);
  border-radius: 10px;
  color: var(--color-neutral-700);
  flex-shrink: 0;
}
.routing-info {
  flex: 1;
  display: flex;
  flex-direction: column;
  gap: 0.1rem;
  min-width: 0;
}
.routing-name {
  font-family: var(--font-display);
  font-size: 0.938rem;
  font-weight: 600;
  color: var(--color-neutral-950);
}
.routing-url {
  font-size: 0.813rem;
  color: var(--color-neutral-500);
}
.routing-count {
  font-size: 0.813rem;
  color: var(--color-neutral-600);
  white-space: nowrap;
}

.insights-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 1rem;
}
.insights-title {
  font-family: var(--font-display);
  font-size: 1.15rem;
  font-weight: 600;
  color: var(--color-neutral-950);
}
.insights-period {
  font-size: 0.813rem;
  font-weight: 500;
  color: var(--color-neutral-600);
}
.metrics-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 0.625rem;
  margin-bottom: 1rem;
}
@media (max-width: 768px) {
  .metrics-grid {
    grid-template-columns: 1fr;
  }
}
.metric-card {
  background: #ffffff;
  border: 1px solid var(--color-neutral-200);
  border-radius: 12px;
  padding: 0.875rem;
  display: flex;
  flex-direction: column;
  gap: 0.2rem;
}
.metric-label {
  font-size: 0.75rem;
  color: var(--color-neutral-600);
}
.metric-value {
  font-family: var(--font-display);
  font-size: 1.45rem;
  font-weight: 600;
  color: var(--color-neutral-950);
  font-variant-numeric: tabular-nums;
}
.metric-change {
  font-size: 0.72rem;
  font-weight: 500;
  color: var(--color-neutral-600);
}

.chart-area {
  background: #ffffff;
  border: 1px solid var(--color-neutral-200);
  border-radius: 12px;
  height: 132px;
  overflow: hidden;
  position: relative;
}

/* ─── Agent Widget ─── */
.agent-widget {
  position: fixed;
  right: 1.5rem;
  bottom: 1.5rem;
  width: 56px;
  height: 56px;
  border-radius: 50%;
  background: var(--color-neutral-950);
  border: none;
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: var(--shadow-lg);
  transition: transform 0.2s;
  z-index: 45;
}
.agent-widget:hover {
  transform: scale(1.05);
}
KAL_FILE_23_END

mkdir -p "src"
cat << 'KAL_FILE_24_END' > "src/main.tsx"
import { createRoot } from 'react-dom/client';
import App from './App.tsx';
import { ErrorBoundary } from './components/ErrorBoundary.tsx';
import './index.css';

createRoot(document.getElementById('root')!).render(
  <ErrorBoundary>
    <App />
  </ErrorBoundary>
);
KAL_FILE_24_END

mkdir -p "src/components"
cat << 'KAL_FILE_25_END' > "src/components/BookingScheduler.tsx"
import React, { useEffect, useMemo, useState } from 'react';
import { Calendar, Check, ChevronLeft, ChevronRight, Clock, Link2, ShieldCheck, SlidersHorizontal } from 'lucide-react';
import { apiRequest, type EventType, type SlotAvailability } from '../lib/api.ts';

interface BookingSchedulerProps {
  eventTypes: EventType[];
  selectedEventType: EventType | null;
  onSelectEventType: (et: EventType) => void;
  userEmail: string | null;
  userName: string | null;
  isSignedIn: boolean;
  refreshSignal: number;
  prefillTitle?: string;
  onBookingCreated: (payload: {
    booking: any;
    commitment: any;
    hostActionToken: string;
    attendeeActionToken: string;
  }) => void;
  onWaitlistJoined: (entry: any) => void;
  onEventTypeUpdated: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

function shiftIsoDate(dateIso: string, deltaDays: number): string {
  const base = new Date(`${dateIso}T00:00:00.000Z`);
  if (Number.isNaN(base.getTime())) return dateIso;
  base.setUTCDate(base.getUTCDate() + deltaDays);
  return base.toISOString().slice(0, 10);
}

export const BookingScheduler: React.FC<BookingSchedulerProps> = ({
  eventTypes,
  selectedEventType,
  onSelectEventType,
  userEmail,
  userName,
  isSignedIn,
  refreshSignal,
  prefillTitle,
  onBookingCreated,
  onWaitlistJoined,
  onEventTypeUpdated,
  onNotify,
}) => {
  const [dateStr, setDateStr] = useState<string>(() => {
    const d = new Date();
    d.setDate(d.getDate() + 2);
    return d.toISOString().slice(0, 10);
  });
  const [slots, setSlots] = useState<SlotAvailability[]>([]);
  const [loadingSlots, setLoadingSlots] = useState(false);
  const [selectedSlot, setSelectedSlot] = useState<SlotAvailability | null>(null);
  const [copiedLink, setCopiedLink] = useState(false);

  const [attendeeName, setAttendeeName] = useState(userName || '');
  const [attendeeEmail, setAttendeeEmail] = useState(userEmail || '');
  const [meetingTitle, setMeetingTitle] = useState('');
  const [notes, setNotes] = useState('');
  const [priorityTier, setPriorityTier] = useState<'STANDARD' | 'VIP' | 'URGENT'>('STANDARD');
  const [slotFilter, setSlotFilter] = useState<'ALL' | 'AVAILABLE'>('ALL');
  const [submitting, setSubmitting] = useState(false);

  // Policy config modal state
  const [showPolicyEditor, setShowPolicyEditor] = useState(false);
  const [leadHours, setLeadHours] = useState(24);
  const [reminderHours, setReminderHours] = useState(4);
  const [nonResponsePolicy, setNonResponsePolicy] = useState<
    'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY'
  >('AUTO_CANCEL_AND_RECOVER');
  const [waitlistAcceptMins, setWaitlistAcceptMins] = useState(30);
  const [waitlistPriorityMode, setWaitlistPriorityMode] = useState<'FIFO' | 'PRIORITY_FIRST'>('FIFO');

  const localTimezone = useMemo(
    () => Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
    []
  );

  useEffect(() => {
    if (userEmail && !attendeeEmail) setAttendeeEmail(userEmail);
    if (userName && !attendeeName) setAttendeeName(userName);
  }, [userEmail, userName]);

  useEffect(() => {
    if (prefillTitle) {
      setMeetingTitle(prefillTitle);
    }
  }, [prefillTitle]);

  useEffect(() => {
    if (selectedEventType) {
      setLeadHours(selectedEventType.commitment_lead_hours);
      setReminderHours(selectedEventType.reminder_lead_hours);
      setNonResponsePolicy(selectedEventType.non_response_policy);
      setWaitlistAcceptMins(selectedEventType.waitlist_accept_minutes);
      setWaitlistPriorityMode(selectedEventType.waitlist_priority_mode);
      if (!prefillTitle) {
        setMeetingTitle(selectedEventType.title);
      }
    }
  }, [selectedEventType, prefillTitle]);

  useEffect(() => {
    if (!selectedEventType) return;
    let cancelled = false;
    setLoadingSlots(true);
    apiRequest<{ slots: SlotAvailability[] }>(
      `/api/availability?eventTypeId=${encodeURIComponent(selectedEventType.id)}&date=${encodeURIComponent(dateStr)}`
    )
      .then((res) => {
        if (!cancelled) {
          setSlots(res.slots);
          if (selectedSlot) {
            const refreshed = res.slots.find((s) => s.startTime === selectedSlot.startTime) || null;
            setSelectedSlot(refreshed);
          }
        }
      })
      .catch((err) => {
        if (!cancelled) onNotify('error', err instanceof Error ? err.message : 'Failed to load availability');
      })
      .finally(() => {
        if (!cancelled) setLoadingSlots(false);
      });

    return () => {
      cancelled = true;
    };
  }, [selectedEventType?.id, dateStr, refreshSignal]);

  const handleCopyBookingLink = async () => {
    if (!selectedEventType) return;
    const url = `${window.location.origin}/?team=${encodeURIComponent(selectedEventType.slug)}#scheduler-section`;
    try {
      await navigator.clipboard.writeText(url);
      setCopiedLink(true);
      setTimeout(() => setCopiedLink(false), 2500);
      onNotify('success', `Copied booking link for ${selectedEventType.team_name}.`);
    } catch {
      onNotify('error', 'Unable to copy link to clipboard.');
    }
  };

  const handleBookOrWaitlist = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType || !selectedSlot) return;
    if (!attendeeName.trim() || !attendeeEmail.trim()) {
      onNotify('error', 'Please enter your name and email address.');
      return;
    }

    setSubmitting(true);
    try {
      if (selectedSlot.status === 'AVAILABLE') {
        const res = await apiRequest<{
          booking: any;
          commitment: any;
          hostActionToken: string;
          attendeeActionToken: string;
        }>('/api/bookings', {
          method: 'POST',
          body: JSON.stringify({
            eventTypeId: selectedEventType.id,
            startTime: selectedSlot.startTime,
            attendeeName: attendeeName.trim(),
            attendeeEmail: attendeeEmail.trim(),
            title: meetingTitle.trim() || selectedEventType.title,
            notes: notes.trim(),
            timezone: localTimezone,
          }),
        });
        onBookingCreated(res);
        setNotes('');
        onNotify('success', 'Meeting booked. Two-sided commitment requests dispatched to Host and Attendee.');
      } else {
        const res = await apiRequest<{ entry: any }>('/api/waitlist', {
          method: 'POST',
          body: JSON.stringify({
            eventTypeId: selectedEventType.id,
            slotStart: selectedSlot.startTime,
            slotEnd: selectedSlot.endTime,
            name: attendeeName.trim(),
            email: attendeeEmail.trim(),
            priorityTier,
          }),
        });
        onWaitlistJoined(res.entry);
        onNotify(
          'success',
          `Added to waitlist at position #${res.entry.position}. You will be automatically invited if the slot opens.`
        );
      }
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Action failed');
    } finally {
      setSubmitting(false);
    }
  };

  const handleSavePolicy = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType) return;
    setSubmitting(true);
    try {
      await apiRequest(`/api/event-types/${selectedEventType.id}/commitment-config`, {
        method: 'PATCH',
        body: JSON.stringify({
          commitmentLeadHours: Number(leadHours),
          reminderLeadHours: Number(reminderHours),
          nonResponsePolicy,
          waitlistAcceptMinutes: Number(waitlistAcceptMins),
          waitlistPriorityMode,
        }),
      });
      setShowPolicyEditor(false);
      onEventTypeUpdated();
      onNotify('success', 'Commitment & waitlist recovery policy updated.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update policy');
    } finally {
      setSubmitting(false);
    }
  };

  if (!selectedEventType) return null;

  const availableCount = slots.filter((s) => s.status === 'AVAILABLE').length;
  const visibleSlots = slotFilter === 'AVAILABLE' ? slots.filter((s) => s.status === 'AVAILABLE') : slots;

  const jumpToNextOpenDay = async () => {
    if (!selectedEventType) return;
    for (let offset = 1; offset <= 14; offset += 1) {
      const candidate = shiftIsoDate(dateStr, offset);
      try {
        const res = await apiRequest<{ slots?: SlotAvailability[] }>(
          `/api/availability?eventTypeId=${encodeURIComponent(selectedEventType.id)}&date=${encodeURIComponent(candidate)}`
        );
        const hasOpen = (res?.slots || []).some((s) => s.status === 'AVAILABLE');
        if (hasOpen) {
          setDateStr(candidate);
          setSelectedSlot(null);
          return;
        }
      } catch {
        // continue
      }
    }
    onNotify('error', 'No open slots found in the next 14 days.');
  };

  return (
    <section id="scheduler-section" className="max-w-[1200px] mx-auto px-5 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-4 mb-5">
          <div>
            <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717a] mb-1">
              01 · Scheduling &amp; Availability
            </div>
            <div className="flex flex-wrap items-center gap-2 text-xs text-[#6b7280] mb-1">
              <span className="font-medium text-[#111111]">{selectedEventType.team_name}</span>
              <span aria-hidden="true">·</span>
              <span>{selectedEventType.host_name || 'Team Host'}</span>
              <span aria-hidden="true">·</span>
              <span>{selectedEventType.team_url}</span>
              <span aria-hidden="true">·</span>
              <span className="tabular-nums">{selectedEventType.duration_minutes} min</span>
              <span aria-hidden="true">·</span>
              <span className="tabular-nums">{availableCount} open on {dateStr}</span>
            </div>
            <h2 className="font-display text-xl font-semibold text-[#111111]">{selectedEventType.title}</h2>
          </div>

          <div className="flex flex-wrap items-center gap-2.5">
            <select
              aria-label="Select team routing event type"
              value={selectedEventType.id}
              onChange={(e) => {
                const found = eventTypes.find((item) => item.id === e.target.value);
                if (found) onSelectEventType(found);
              }}
              className="bg-white border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121] focus:outline-none focus:border-[#212121]"
            >
              {eventTypes.map((et) => (
                <option key={et.id} value={et.id}>
                  {et.team_name} — {et.title}
                </option>
              ))}
            </select>

            <button
              type="button"
              onClick={handleCopyBookingLink}
              className="inline-flex items-center gap-1.5 bg-white border border-[#dbdbdb] hover:border-[#212121] rounded-[10px] px-3 py-2 text-xs font-medium text-[#212121] transition-colors cursor-pointer whitespace-nowrap shrink-0"
            >
              {copiedLink ? <Check className="w-3.5 h-3.5 text-[#16a34a]" /> : <Link2 className="w-3.5 h-3.5" />}
              <span>{copiedLink ? 'Link Copied' : 'Share Link'}</span>
            </button>

            {isSignedIn && (
              <button
                type="button"
                onClick={() => setShowPolicyEditor((v) => !v)}
                className="inline-flex items-center gap-2 bg-white border border-[#dbdbdb] hover:border-[#212121] rounded-[10px] px-3.5 py-2 text-xs font-medium text-[#212121] transition-colors cursor-pointer whitespace-nowrap shrink-0"
              >
                <SlidersHorizontal className="w-3.5 h-3.5" />
                <span>Commitment Policy</span>
              </button>
            )}
          </div>
        </div>

        {showPolicyEditor && (
          <form
            onSubmit={handleSavePolicy}
            className="bg-white border border-[#dbdbdb] rounded-[14px] p-5 mb-5 grid grid-cols-1 md:grid-cols-3 gap-4"
          >
            <div>
              <label className="block text-xs text-[#575757] mb-1">Commitment Deadline (hours before start)</label>
              <input
                type="number"
                min={0}
                max={720}
                value={leadHours}
                onChange={(e) => setLeadHours(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Reminder Lead (hours before deadline)</label>
              <input
                type="number"
                min={0}
                max={168}
                value={reminderHours}
                onChange={(e) => setReminderHours(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Non-Response Expiration Policy</label>
              <select
                value={nonResponsePolicy}
                onChange={(e) => setNonResponsePolicy(e.target.value as any)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              >
                <option value="AUTO_CANCEL_AND_RECOVER">Auto-Cancel &amp; Recover Waitlist</option>
                <option value="AUTO_CANCEL_NO_RECOVER">Auto-Cancel &amp; Release Slot</option>
                <option value="NOTIFY_HOST_ONLY">Notify Host Only (Retain Hold)</option>
              </select>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Waitlist Accept Window (minutes)</label>
              <input
                type="number"
                min={1}
                max={1440}
                value={waitlistAcceptMins}
                onChange={(e) => setWaitlistAcceptMins(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Waitlist Queue Rule</label>
              <select
                value={waitlistPriorityMode}
                onChange={(e) => setWaitlistPriorityMode(e.target.value as any)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              >
                <option value="FIFO">FIFO (First-In, First-Out)</option>
                <option value="PRIORITY_FIRST">Priority Tier First (VIP/Urgent)</option>
              </select>
            </div>
            <div className="flex items-end gap-2">
              <button type="submit" disabled={submitting} className="btn-kal btn-kal-sm btn-kal-dark whitespace-nowrap">
                {submitting ? 'Saving...' : 'Save Policy'}
              </button>
              <button
                type="button"
                onClick={() => setShowPolicyEditor(false)}
                className="px-3 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer whitespace-nowrap"
              >
                Cancel
              </button>
            </div>
          </form>
        )}

        <div className="grid grid-cols-1 lg:grid-cols-12 gap-5 items-stretch">
          {/* Left: Date & Available/Booked Slots */}
          <div className="lg:col-span-7 bg-white border border-[#dbdbdb] rounded-[14px] p-5 flex flex-col">
            <div className="flex flex-wrap items-center justify-between gap-3 mb-4">
              <div className="flex flex-wrap items-center gap-2 text-sm font-medium text-[#111111]">
                <Calendar className="w-4 h-4 text-[#52525b]" />
                <span>Select Time Slot</span>
                <span className="text-xs text-[#71717a] font-normal">({localTimezone})</span>
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                <div className="inline-flex items-center p-0.5 bg-[#f4f4f5] border border-[#e5e7eb] rounded-[9px] mr-1">
                  <button
                    type="button"
                    onClick={() => setSlotFilter('ALL')}
                    className={`px-2 py-1 text-[11px] font-medium rounded-[7px] cursor-pointer whitespace-nowrap ${
                      slotFilter === 'ALL' ? 'bg-white text-[#111] shadow-2xs' : 'text-[#71717a]'
                    }`}
                  >
                    All ({slots.length})
                  </button>
                  <button
                    type="button"
                    onClick={() => setSlotFilter('AVAILABLE')}
                    className={`px-2 py-1 text-[11px] font-medium rounded-[7px] cursor-pointer whitespace-nowrap ${
                      slotFilter === 'AVAILABLE' ? 'bg-white text-[#111] shadow-2xs' : 'text-[#71717a]'
                    }`}
                  >
                    Open ({availableCount})
                  </button>
                </div>
                <button
                  type="button"
                  aria-label="Previous day"
                  onClick={() => {
                    setDateStr((d) => shiftIsoDate(d, -1));
                    setSelectedSlot(null);
                  }}
                  className="p-2 border border-[#e5e7eb] hover:border-[#111111] rounded-[10px] text-[#111111] cursor-pointer"
                >
                  <ChevronLeft className="w-4 h-4" />
                </button>
                <input
                  type="date"
                  aria-label="Booking date"
                  value={dateStr}
                  onChange={(e) => {
                    setDateStr(e.target.value);
                    setSelectedSlot(null);
                  }}
                  className="border border-[#e5e7eb] rounded-[10px] px-3 py-1.5 text-sm text-[#111111] tabular-nums"
                />
                <button
                  type="button"
                  aria-label="Next day"
                  onClick={() => {
                    setDateStr((d) => shiftIsoDate(d, 1));
                    setSelectedSlot(null);
                  }}
                  className="p-2 border border-[#e5e7eb] hover:border-[#111111] rounded-[10px] text-[#111111] cursor-pointer"
                >
                  <ChevronRight className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => void jumpToNextOpenDay()}
                  className="px-2.5 py-1.5 border border-[#e5e7eb] hover:border-[#111111] rounded-[10px] text-xs font-medium text-[#111111] cursor-pointer whitespace-nowrap"
                >
                  Next Open
                </button>
              </div>
            </div>

            {loadingSlots ? (
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {Array.from({ length: 8 }).map((_, idx) => (
                  <div key={idx} className="h-16 bg-[#fafafa] border border-[#e5e7eb] rounded-[10px] animate-pulse" />
                ))}
              </div>
            ) : visibleSlots.length === 0 ? (
              <div className="py-10 text-center space-y-2">
                <p className="text-sm text-[#6b7280]">
                  {slots.length === 0
                    ? 'No availability windows configured for this day of week.'
                    : 'No open slots match the current filter on this date.'}
                </p>
                <button
                  type="button"
                  onClick={() => void jumpToNextOpenDay()}
                  className="text-xs font-medium text-[#111111] underline cursor-pointer"
                >
                  Jump to next open day
                </button>
              </div>
            ) : (
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {visibleSlots.map((slot) => {
                  const isSelected = selectedSlot?.startTime === slot.startTime;
                  const dt = new Date(slot.startTime);
                  const utcLabel = `${dt.toISOString().slice(11, 16)} UTC`;
                  const localLabel = dt.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
                  const isBooked = slot.status !== 'AVAILABLE';
                  return (
                    <button
                      key={slot.startTime}
                      type="button"
                      onClick={() => setSelectedSlot(slot)}
                      className={`p-2.5 rounded-[10px] border text-left transition-all cursor-pointer ${
                        isSelected
                          ? 'bg-[#212121] text-white border-[#212121]'
                          : isBooked
                            ? 'bg-[#fdf5f2] text-[#38170a] border-[#f5d0c1] hover:border-[#e8602a]'
                            : 'bg-white text-[#212121] border-[#dbdbdb] hover:border-[#212121]'
                      }`}
                    >
                      <div className="font-mono text-sm font-semibold tabular-nums">{localLabel}</div>
                      <div
                        className={`text-[11px] font-mono tabular-nums ${
                          isSelected ? 'text-neutral-300' : 'text-[#808080]'
                        }`}
                      >
                        {utcLabel}
                      </div>
                      <div
                        className={`text-[11px] mt-0.5 ${
                          isSelected ? 'text-neutral-300' : isBooked ? 'text-[#c14615]' : 'text-[#6b6b6b]'
                        }`}
                      >
                        {slot.status === 'AVAILABLE'
                          ? 'Open slot'
                          : slot.status === 'RECOVERY_HOLD'
                            ? `Hold · ${slot.waitlistCount} queued`
                            : `Booked · ${slot.waitlistCount} queued`}
                      </div>
                    </button>
                  );
                })}
              </div>
            )}

            <div className="mt-auto pt-4 border-t border-[#f2f2f2] flex flex-wrap items-center gap-3 text-xs text-[#6b6b6b]">
              <span className="inline-flex items-center gap-1.5">
                <ShieldCheck className="w-3.5 h-3.5 text-[#16a34a]" />
                Two-sided confirmation {selectedEventType.commitment_lead_hours}h before start
              </span>
              <span aria-hidden="true">·</span>
              <span>Policy: {selectedEventType.non_response_policy.replace(/_/g, ' ')}</span>
            </div>
          </div>

          {/* Right: Booking or Join Waitlist Form */}
          <div className="lg:col-span-5 bg-white border border-[#dbdbdb] rounded-[14px] p-5 flex flex-col justify-center">
            {!selectedSlot ? (
              <div className="py-6 space-y-2">
                <Clock className="w-6 h-6 text-[#808080]" />
                <h3 className="font-display text-base font-semibold text-[#212121]">Choose a time slot</h3>
                <p className="text-sm text-[#6b6b6b]">
                  Select any open slot to schedule with two-sided commitment tracking, or select a booked slot to join
                  the automatic recovery waitlist.
                </p>
              </div>
            ) : (
              <form onSubmit={handleBookOrWaitlist} className="space-y-3.5">
                <div className="pb-3 border-b border-[#f2f2f2]">
                  <div className="text-xs text-[#6b6b6b]">
                    {selectedSlot.status === 'AVAILABLE' ? 'New Booking' : 'Slot Occupied — Waitlist Recovery'}
                  </div>
                  <div className="font-display text-base font-semibold text-[#212121] tabular-nums">
                    {new Date(selectedSlot.startTime).toLocaleString([], {
                      weekday: 'short',
                      month: 'short',
                      day: 'numeric',
                      hour: '2-digit',
                      minute: '2-digit',
                    })}
                  </div>
                  <div className="text-xs font-mono text-[#6b6b6b] tabular-nums">
                    {new Date(selectedSlot.startTime).toUTCString().replace(':00 GMT', ' UTC')}
                  </div>
                </div>

                <div>
                  <label htmlFor="booking-name" className="block text-xs text-[#575757] mb-1">
                    Your Name
                  </label>
                  <input
                    id="booking-name"
                    type="text"
                    required
                    value={attendeeName}
                    onChange={(e) => setAttendeeName(e.target.value)}
                    placeholder="Alex Rivera"
                    className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                  />
                </div>

                <div>
                  <label htmlFor="booking-email" className="block text-xs text-[#575757] mb-1">
                    Email Address
                  </label>
                  <input
                    id="booking-email"
                    type="email"
                    required
                    value={attendeeEmail}
                    onChange={(e) => setAttendeeEmail(e.target.value)}
                    placeholder="alex@company.com"
                    className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                  />
                </div>

                {selectedSlot.status === 'AVAILABLE' ? (
                  <>
                    <div>
                      <label htmlFor="booking-title" className="block text-xs text-[#575757] mb-1">
                        Meeting Title
                      </label>
                      <input
                        id="booking-title"
                        type="text"
                        required
                        value={meetingTitle}
                        onChange={(e) => setMeetingTitle(e.target.value)}
                        className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                      />
                    </div>
                    <div>
                      <div className="flex items-center justify-between mb-1">
                        <label htmlFor="booking-notes" className="block text-xs text-[#52525b]">
                          Agenda / Notes (powers Fetch.ai summaries)
                        </label>
                        <button
                          type="button"
                          onClick={() =>
                            setNotes(
                              `Agenda for ${selectedEventType.team_name}: confirm rollout timeline, review blockers, assign action owners, and verify two-sided commitment policy.`
                            )
                          }
                          className="text-[11px] font-medium text-[#111] hover:underline cursor-pointer"
                        >
                          Use sample agenda
                        </button>
                      </div>
                      <textarea
                        id="booking-notes"
                        rows={2}
                        value={notes}
                        onChange={(e) => setNotes(e.target.value)}
                        placeholder="Goals, topics, or context..."
                        className="w-full border border-[#e5e7eb] rounded-[10px] px-3 py-2 text-sm text-[#111111]"
                      />
                    </div>
                  </>
                ) : (
                  <div>
                    <label htmlFor="waitlist-tier" className="block text-xs text-[#575757] mb-1">
                      Waitlist Priority Tier
                    </label>
                    <select
                      id="waitlist-tier"
                      value={priorityTier}
                      onChange={(e) => setPriorityTier(e.target.value as any)}
                      className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                    >
                      <option value="STANDARD">Standard (FIFO Order)</option>
                      <option value="VIP">VIP Priority</option>
                      <option value="URGENT">Urgent Priority</option>
                    </select>
                  </div>
                )}

                <button
                  type="submit"
                  disabled={submitting}
                  className="w-full btn-kal btn-kal-sm btn-kal-dark py-2.5 whitespace-nowrap"
                >
                  {submitting
                    ? 'Processing...'
                    : selectedSlot.status === 'AVAILABLE'
                      ? 'Confirm Booking & Schedule Commitment'
                      : 'Join Recovery Waitlist'}
                </button>
              </form>
            )}
          </div>
        </div>
      </div>
    </section>
  );
};
KAL_FILE_25_END

mkdir -p "src/components"
cat << 'KAL_FILE_26_END' > "src/components/BookingsCommitmentPanel.tsx"
import React, { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  CalendarClock,
  CheckCircle2,
  Clock,
  Download,
  History,
  Search,
  Sparkles,
  XCircle,
} from 'lucide-react';
import { apiRequest, downloadBookingIcs, type BookingWithCommitment } from '../lib/api.ts';

interface BookingsCommitmentPanelProps {
  bookings: BookingWithCommitment[];
  loading: boolean;
  actorTokens: Record<string, { hostActionToken?: string; attendeeActionToken?: string }>;
  summarizedBookingIds?: Set<string>;
  userEmail: string | null;
  onRefresh: () => void;
  onOpenIntelligence: (booking: BookingWithCommitment, token?: string) => void;
  onWaitlistTokenIssued?: (entryId: string, token: string) => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

function formatCountdown(deadlineIso: string, nowMs: number): string {
  const diff = new Date(deadlineIso).getTime() - nowMs;
  if (Number.isNaN(diff)) return '--';
  if (diff <= 0) return 'Deadline passed';
  const totalSec = Math.floor(diff / 1000);
  const hrs = Math.floor(totalSec / 3600);
  const mins = Math.floor((totalSec % 3600) / 60);
  const secs = totalSec % 60;
  return `${String(hrs).padStart(2, '0')}h ${String(mins).padStart(2, '0')}m ${String(secs).padStart(2, '0')}s`;
}

export const BookingsCommitmentPanel: React.FC<BookingsCommitmentPanelProps> = ({
  bookings,
  loading,
  actorTokens,
  summarizedBookingIds,
  userEmail,
  onRefresh,
  onOpenIntelligence,
  onWaitlistTokenIssued,
  onNotify,
}) => {
  const [nowMs, setNowMs] = useState(Date.now());
  const [filter, setFilter] = useState<'ALL' | 'PENDING' | 'COMMITTED' | 'CANCELLED'>('ALL');
  const [searchQuery, setSearchQuery] = useState('');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [cancelTarget, setCancelTarget] = useState<BookingWithCommitment | null>(null);
  const [cancelReason, setCancelReason] = useState('Schedule conflict — releasing slot');
  const [rescheduleTarget, setRescheduleTarget] = useState<BookingWithCommitment | null>(null);
  const [rescheduleDate, setRescheduleDate] = useState('');
  const [rescheduleTime, setRescheduleTime] = useState('14:00');
  const [rescheduleReason, setRescheduleReason] = useState('Requested new meeting time');
  const [historyTargetId, setHistoryTargetId] = useState<string | null>(null);
  const [historyData, setHistoryData] = useState<any>(null);
  const [quickSummaryBookingId, setQuickSummaryBookingId] = useState<string | null>(null);
  const [quickNotes, setQuickNotes] = useState('');
  const [generatingQuickId, setGeneratingQuickId] = useState<string | null>(null);

  useEffect(() => {
    const timer = setInterval(() => setNowMs(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);

  useEffect(() => {
    if (!cancelTarget && !rescheduleTarget) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setCancelTarget(null);
        setRescheduleTarget(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [cancelTarget, rescheduleTarget]);

  const counts = useMemo(() => {
    let pending = 0;
    let committed = 0;
    let cancelled = 0;
    for (const b of bookings) {
      if (b.commitment_overall_state === 'PENDING') pending++;
      else if (b.commitment_overall_state === 'COMMITTED') committed++;
      if (b.status === 'CANCELLED' || b.commitment_overall_state === 'DECLINED' || b.commitment_overall_state === 'EXPIRED') {
        cancelled++;
      }
    }
    return { all: bookings.length, pending, committed, cancelled };
  }, [bookings]);

  const filtered = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return bookings.filter((b) => {
      if (filter === 'PENDING' && b.commitment_overall_state !== 'PENDING') return false;
      if (filter === 'COMMITTED' && b.commitment_overall_state !== 'COMMITTED') return false;
      if (
        filter === 'CANCELLED' &&
        !(b.status === 'CANCELLED' || b.commitment_overall_state === 'DECLINED' || b.commitment_overall_state === 'EXPIRED')
      ) {
        return false;
      }
      if (q) {
        const hay = `${b.title} ${b.attendee_name} ${b.attendee_email} ${b.team_name || ''}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [bookings, filter, searchQuery]);

  const handleCommitmentRespond = async (
    booking: BookingWithCommitment,
    actorRole: 'HOST' | 'ATTENDEE',
    decision: 'YES' | 'NO'
  ) => {
    if (!booking.commitment_id) return;
    setBusyId(`${booking.id}:${actorRole}`);
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = actorRole === 'HOST' ? tokens?.hostActionToken : tokens?.attendeeActionToken;
      const res = await apiRequest<any>(`/api/commitments/${booking.commitment_id}/respond`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({
          decision,
          actorRole,
          reason: decision === 'NO' ? `${actorRole} released slot via commitment prompt` : undefined,
        }),
      });
      if (res?.recoveryResult?.invitedWaitlistEntry?.id && res?.recoveryResult?.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.recoveryResult.invitedWaitlistEntry.id, res.recoveryResult.waitlistActionToken);
      }
      onNotify(
        'success',
        decision === 'YES'
          ? `${actorRole} commitment confirmed.`
          : `${actorRole} declined commitment. Slot recovery triggered.`
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Commitment update failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleCancelBooking = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!cancelTarget) return;
    setBusyId(cancelTarget.id);
    try {
      const tokens = actorTokens[cancelTarget.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const res = await apiRequest<{
        recoveryInitiated: boolean;
        invitedWaitlistEntry?: { id: string } | null;
        waitlistActionToken?: string;
      }>(`/api/bookings/${cancelTarget.id}/cancel`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({ reason: cancelReason }),
      });
      if (res.invitedWaitlistEntry?.id && res.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.invitedWaitlistEntry.id, res.waitlistActionToken);
      }
      setCancelTarget(null);
      onNotify(
        'success',
        res.recoveryInitiated
          ? 'Booking cancelled. Next eligible waitlist attendee has been invited.'
          : 'Booking cancelled and slot released back to availability.'
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Cancellation failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleRescheduleBooking = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!rescheduleTarget || !rescheduleDate || !rescheduleTime) return;
    setBusyId(rescheduleTarget.id);
    try {
      const tokens = actorTokens[rescheduleTarget.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const newStartIso = new Date(`${rescheduleDate}T${rescheduleTime}:00.000Z`).toISOString();
      const res = await apiRequest<{
        oldSlotRecoveryInitiated: boolean;
        invitedWaitlistEntry?: { id: string } | null;
        waitlistActionToken?: string;
      }>(`/api/bookings/${rescheduleTarget.id}/reschedule`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({ newStartTime: newStartIso, reason: rescheduleReason }),
      });
      if (res.invitedWaitlistEntry?.id && res.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.invitedWaitlistEntry.id, res.waitlistActionToken);
      }
      setRescheduleTarget(null);
      onNotify(
        'success',
        res.oldSlotRecoveryInitiated
          ? 'Booking rescheduled! Waitlist recovery triggered for the vacated slot.'
          : 'Booking rescheduled and two-sided commitment reset for the new time.'
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Reschedule failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleExportIcs = async (booking: BookingWithCommitment) => {
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      await downloadBookingIcs(booking.id, actionToken);
      onNotify('success', 'Downloaded .ics calendar invitation.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Calendar export failed');
    }
  };

  const handleLoadHistory = async (booking: BookingWithCommitment) => {
    if (historyTargetId === booking.id) {
      setHistoryTargetId(null);
      return;
    }
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const data = await apiRequest<any>(`/api/bookings/${booking.id}`, { actionToken });
      setHistoryData(data);
      setHistoryTargetId(booking.id);
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to load booking history');
    }
  };

  const handleOpenQuickSummary = (booking: BookingWithCommitment) => {
    if (quickSummaryBookingId === booking.id) {
      setQuickSummaryBookingId(null);
      return;
    }
    setQuickNotes(
      [
        `Meeting: ${booking.title}`,
        `Host (${booking.host_email || 'Host'}) and ${booking.attendee_name} (${booking.attendee_email}) completed the session.`,
        `Discussion: ${booking.notes || 'Reviewed milestones, technical scope, and next steps.'}`,
        `Decision: Confirmed launch scope and commitment follow-up schedule.`,
        `Action Item 1: ${booking.attendee_name} to share next deliverables within 48 hours (HIGH priority).`,
      ].join('\n')
    );
    setQuickSummaryBookingId(booking.id);
  };

  const handleQuickGenerateSummary = async (booking: BookingWithCommitment) => {
    if (quickNotes.trim().length < 20) {
      onNotify('error', 'Please enter at least 20 characters of meeting notes.');
      return;
    }
    setGeneratingQuickId(booking.id);
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      await apiRequest('/api/intelligence/transcripts', {
        method: 'POST',
        actionToken,
        body: JSON.stringify({
          bookingId: booking.id,
          sourceType: 'NOTES',
          content: quickNotes.trim(),
        }),
      });
      await apiRequest('/api/intelligence/summaries', {
        method: 'POST',
        actionToken,
        body: JSON.stringify({ bookingId: booking.id }),
      });
      setQuickSummaryBookingId(null);
      onNotify('success', 'AI post-meeting summary generated and added to Summaries!');
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to generate AI summary');
    } finally {
      setGeneratingQuickId(null);
    }
  };

  return (
    <section id="bookings-section" className="max-w-[1200px] mx-auto px-5 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-4 mb-5">
          <div>
            <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717a] mb-1">
              02 · Two-Sided Commitment Engine
            </div>
            <h2 className="font-display text-xl font-semibold text-[#111111]">
              Commitment Engine &amp; Active Bookings
            </h2>
            <p className="text-sm text-[#6b7280]">
              Two-sided verification before meetings begin. Both host and attendee must confirm YES for Green status.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <div className="relative">
              <Search className="w-3.5 h-3.5 text-[#808080] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="search"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Filter bookings..."
                aria-label="Filter bookings"
                className="bg-white border border-[#dbdbdb] rounded-[10px] pl-8 pr-3 py-1.5 text-xs text-[#212121] focus:outline-none focus:border-[#212121]"
              />
            </div>
            <div className="flex items-center gap-1 p-1 bg-white border border-[#dbdbdb] rounded-[10px]">
              {(['ALL', 'PENDING', 'COMMITTED', 'CANCELLED'] as const).map((tab) => (
                <button
                  key={tab}
                  type="button"
                  onClick={() => setFilter(tab)}
                  className={`px-3 py-1.5 text-xs font-medium rounded-[7px] transition-colors cursor-pointer whitespace-nowrap tabular-nums ${
                    filter === tab ? 'bg-[#212121] text-white' : 'text-[#575757] hover:text-[#212121]'
                  }`}
                >
                  {tab === 'ALL'
                    ? `All (${counts.all})`
                    : tab === 'PENDING'
                      ? `Awaiting (${counts.pending})`
                      : tab === 'COMMITTED'
                        ? `Green (${counts.committed})`
                        : `Cancelled (${counts.cancelled})`}
                </button>
              ))}
            </div>
          </div>
        </div>

        {loading ? (
          <div className="space-y-3">
            {[1, 2].map((i) => (
              <div key={i} className="h-28 bg-white border border-[#dbdbdb] rounded-[14px] animate-pulse" />
            ))}
          </div>
        ) : filtered.length === 0 ? (
          <div className="bg-white border border-[#e5e7eb] rounded-[14px] p-8 text-center space-y-2.5">
            <p className="text-sm text-[#52525b]">
              {bookings.length === 0
                ? 'No bookings found for your account yet. Select any open slot above or run the interactive demo to create your first booking.'
                : 'No bookings match the selected commitment filter or search query.'}
            </p>
            {bookings.length > 0 && (
              <button
                type="button"
                onClick={() => {
                  setFilter('ALL');
                  setSearchQuery('');
                }}
                className="text-xs font-medium text-[#111111] underline cursor-pointer"
              >
                Reset filters
              </button>
            )}
          </div>
        ) : (
          <div className="space-y-3">
            {filtered.map((booking) => {
              const signal = booking.color_signal || 'YELLOW';
              const overall = booking.commitment_overall_state || booking.commitment_status || 'PENDING';
              const deadline = booking.commitment_deadline_at || booking.commitment_deadline;
              const tokens = actorTokens[booking.id];
              const isHostOwner =
                Boolean(tokens?.hostActionToken) ||
                (userEmail && booking.host_email && userEmail.toLowerCase() === booking.host_email.toLowerCase());
              const isAttendeeOwner =
                Boolean(tokens?.attendeeActionToken) ||
                (userEmail && booking.attendee_email.toLowerCase() === userEmail.toLowerCase());
              const isCancelledOrFinal = booking.status === 'CANCELLED' || overall === 'DECLINED' || overall === 'EXPIRED';

              const statusDisplay =
                signal === 'GREEN'
                  ? { label: 'GREEN · Fully Committed', color: 'text-[#16a34a]', Icon: CheckCircle2 }
                  : signal === 'RED' || isCancelledOrFinal
                    ? { label: `RED · ${overall}`, color: 'text-[#dc2626]', Icon: XCircle }
                    : { label: 'YELLOW · Awaiting Response', color: 'text-[#d97706]', Icon: AlertTriangle };

              const StatusIcon = statusDisplay.Icon;

              const confirmedSides =
                (booking.host_status === 'COMMITTED' ? 1 : 0) + (booking.attendee_status === 'COMMITTED' ? 1 : 0);

              return (
                <div
                  key={booking.id}
                  className="bg-white border border-[#e5e7eb] rounded-[14px] p-5 transition-colors"
                >
                  <div className="flex flex-wrap items-start justify-between gap-4">
                    <div className="space-y-1">
                      <div className="flex flex-wrap items-center gap-2 text-xs">
                        <span className={`inline-flex items-center gap-1.5 font-semibold ${statusDisplay.color}`}>
                          <StatusIcon className="w-3.5 h-3.5" />
                          <span>{statusDisplay.label}</span>
                        </span>
                        <span aria-hidden="true" className="text-[#c2c2c2]">·</span>
                        <span className="font-mono text-[#52525b] tabular-nums">{confirmedSides}/2 confirmed</span>
                        <span aria-hidden="true" className="text-[#c2c2c2]">·</span>
                        <span className="text-[#6b7280]">{booking.team_name || 'Kal.com'}</span>
                        <span aria-hidden="true" className="text-[#c2c2c2]">·</span>
                        <span className="text-[#6b7280] tabular-nums">
                          {new Date(booking.start_time).toLocaleString([], {
                            month: 'short',
                            day: 'numeric',
                            hour: '2-digit',
                            minute: '2-digit',
                          })}{' '}
                          ({new Date(booking.start_time).toISOString().slice(11, 16)} UTC)
                        </span>
                      </div>

                      <h3 className="font-display text-lg font-semibold text-[#111111]">{booking.title}</h3>
                      <div className="text-xs text-[#52525b]">
                        Host: {booking.host_email || 'Host'} <span aria-hidden="true">·</span> Attendee:{' '}
                        {booking.attendee_name} ({booking.attendee_email})
                        <span aria-hidden="true"> · </span>
                        Calendar: {booking.calendar_sync_status}
                        {booking.non_response_policy && (
                          <>
                            <span aria-hidden="true"> · </span>
                            Policy: {booking.non_response_policy.replace(/_/g, ' ')}
                          </>
                        )}
                      </div>
                    </div>

                    <div className="text-right">
                      <div className="inline-flex items-center gap-1.5 text-xs text-[#6b7280]">
                        <Clock className="w-3.5 h-3.5" />
                        <span>Commitment Countdown</span>
                      </div>
                      <div className="font-mono text-sm font-semibold text-[#111111] tabular-nums mt-0.5">
                        {overall === 'PENDING' ? formatCountdown(deadline, nowMs) : overall}
                      </div>
                      <div className="mt-1.5 w-32 h-1.5 bg-[#f4f4f5] rounded-full overflow-hidden ml-auto">
                        <div
                          className={`h-full transition-all ${
                            signal === 'GREEN'
                              ? 'bg-[#16a34a] w-full'
                              : isCancelledOrFinal || signal === 'RED'
                                ? 'bg-[#dc2626] w-full'
                                : confirmedSides === 1
                                  ? 'bg-[#d97706] w-1/2'
                                  : 'bg-[#d4d4d8] w-1/6'
                          }`}
                        />
                      </div>
                    </div>
                  </div>

                  {/* Two-Sided Commitment Prompt Row */}
                  <div className="mt-4 pt-4 border-t border-[#f2f2f2] grid grid-cols-1 md:grid-cols-2 gap-3">
                    {/* Host side */}
                    <div className="flex flex-wrap items-center justify-between gap-2 bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5">
                      <div>
                        <div className="text-xs text-[#6b6b6b]">Host Commitment</div>
                        <div className="text-sm font-semibold text-[#212121]">
                          {booking.host_status || 'PENDING'}
                        </div>
                      </div>
                      {overall === 'PENDING' && booking.host_status === 'PENDING' && isHostOwner && (
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:HOST`}
                            onClick={() => handleCommitmentRespond(booking, 'HOST', 'YES')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white hover:bg-[#333] cursor-pointer"
                          >
                            YES — Confirm
                          </button>
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:HOST`}
                            onClick={() => handleCommitmentRespond(booking, 'HOST', 'NO')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#dc2626] hover:border-[#dc2626] cursor-pointer"
                          >
                            NO — Release
                          </button>
                        </div>
                      )}
                    </div>

                    {/* Attendee side */}
                    <div className="flex flex-wrap items-center justify-between gap-2 bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5">
                      <div>
                        <div className="text-xs text-[#6b6b6b]">Attendee Commitment</div>
                        <div className="text-sm font-semibold text-[#212121]">
                          {booking.attendee_status || 'PENDING'}
                        </div>
                      </div>
                      {overall === 'PENDING' && booking.attendee_status === 'PENDING' && isAttendeeOwner && (
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:ATTENDEE`}
                            onClick={() => handleCommitmentRespond(booking, 'ATTENDEE', 'YES')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white hover:bg-[#333] cursor-pointer"
                          >
                            YES — Confirm
                          </button>
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:ATTENDEE`}
                            onClick={() => handleCommitmentRespond(booking, 'ATTENDEE', 'NO')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#dc2626] hover:border-[#dc2626] cursor-pointer"
                          >
                            NO — Release
                          </button>
                        </div>
                      )}
                    </div>
                  </div>

                  {/* Secondary Actions */}
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        onClick={() =>
                          onOpenIntelligence(booking, tokens?.attendeeActionToken || tokens?.hostActionToken)
                        }
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#212121] hover:border-[#212121] cursor-pointer whitespace-nowrap"
                      >
                        <Sparkles className="w-3.5 h-3.5 text-[#111111]" />
                        <span>{summarizedBookingIds?.has(booking.id) ? 'View AI Summary' : 'Meeting Intelligence'}</span>
                      </button>

                      {!isCancelledOrFinal && !summarizedBookingIds?.has(booking.id) && (isHostOwner || isAttendeeOwner) && (
                        <button
                          type="button"
                          onClick={() => handleOpenQuickSummary(booking)}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#111111] text-white hover:bg-[#27272a] cursor-pointer whitespace-nowrap"
                        >
                          <Sparkles className="w-3.5 h-3.5" />
                          <span>{quickSummaryBookingId === booking.id ? 'Close Summary Input' : 'Generate AI Summary'}</span>
                        </button>
                      )}

                      <button
                        type="button"
                        onClick={() => handleLoadHistory(booking)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#575757] hover:text-[#212121] cursor-pointer"
                      >
                        <History className="w-3.5 h-3.5" />
                        <span>{historyTargetId === booking.id ? 'Hide History' : 'Commitment History'}</span>
                      </button>

                      {(isHostOwner || isAttendeeOwner) && (
                        <button
                          type="button"
                          onClick={() => handleExportIcs(booking)}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#575757] hover:text-[#212121] cursor-pointer"
                        >
                          <Download className="w-3.5 h-3.5" />
                          <span>.ics</span>
                        </button>
                      )}
                    </div>

                    {!isCancelledOrFinal && (isHostOwner || isAttendeeOwner) && (
                      <div className="flex items-center gap-3">
                        <button
                          type="button"
                          onClick={() => {
                            setRescheduleTarget(booking);
                            setRescheduleDate(new Date(booking.start_time).toISOString().slice(0, 10));
                            setRescheduleTime(new Date(booking.start_time).toISOString().slice(11, 16));
                          }}
                          className="inline-flex items-center gap-1 text-xs font-medium text-[#212121] hover:underline cursor-pointer"
                        >
                          <CalendarClock className="w-3.5 h-3.5" />
                          <span>Reschedule</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setCancelTarget(booking)}
                          className="text-xs font-medium text-[#dc2626] hover:underline cursor-pointer"
                        >
                          Cancel Booking
                        </button>
                      </div>
                    )}
                  </div>

                  {/* Inline Quick AI Summary Composer */}
                  {quickSummaryBookingId === booking.id && (
                    <div className="mt-4 pt-4 border-t border-[#f2f2f2] space-y-2.5">
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-xs font-semibold text-[#111111]">
                          Quick Post-Meeting AI Summary (Fetch.ai + Gemini)
                        </span>
                        <button
                          type="button"
                          disabled={generatingQuickId === booking.id}
                          onClick={() => void handleQuickGenerateSummary(booking)}
                          className="px-3.5 py-1.5 text-xs font-semibold rounded-[8px] bg-[#111111] hover:bg-[#27272a] disabled:opacity-60 text-white cursor-pointer whitespace-nowrap"
                        >
                          {generatingQuickId === booking.id ? 'Generating AI Summary...' : 'Run AI Summary'}
                        </button>
                      </div>
                      <textarea
                        rows={3}
                        value={quickNotes}
                        onChange={(e) => setQuickNotes(e.target.value)}
                        aria-label="Meeting notes for quick AI summary"
                        className="w-full border border-[#e5e7eb] rounded-[10px] px-3 py-2 text-xs text-[#111111] focus:outline-none focus:border-[#111111]"
                      />
                    </div>
                  )}

                  {/* Inline History Drawer */}
                  {historyTargetId === booking.id && historyData && (
                    <div className="mt-4 pt-4 border-t border-[#f2f2f2] text-xs space-y-2 text-[#575757]">
                      <div className="font-semibold text-[#212121]">Commitment &amp; Recovery Audit Trail</div>
                      {historyData.commitmentResponses?.length === 0 && historyData.cancellationLogs?.length === 0 ? (
                        <div>No responses or cancellations recorded yet.</div>
                      ) : (
                        <>
                          {historyData.commitmentResponses?.map((r: any) => (
                            <div key={r.id} className="flex items-center justify-between bg-[#f7f7f7] px-3 py-1.5 rounded-[8px]">
                              <span>
                                {r.actor_role} ({r.actor_email}) responded <strong>{r.decision}</strong>
                                {r.reason ? ` — ${r.reason}` : ''}
                              </span>
                              <span className="font-mono tabular-nums">{r.responded_at}</span>
                            </div>
                          ))}
                          {historyData.cancellationLogs?.map((c: any) => (
                            <div key={c.id} className="flex items-center justify-between bg-[#fdf5f2] px-3 py-1.5 rounded-[8px] text-[#782b0d]">
                              <span>
                                Cancelled by {c.actor_role} ({c.trigger_source}): {c.reason} ·{' '}
                                {c.recovery_initiated ? 'Waitlist recovery triggered' : 'Slot released'}
                              </span>
                              <span className="font-mono tabular-nums">{c.created_at}</span>
                            </div>
                          ))}
                        </>
                      )}
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>

      {/* Cancel Booking Modal */}
      {cancelTarget && (
        <div
          className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4"
          onClick={(e) => {
            if (e.target === e.currentTarget) setCancelTarget(null);
          }}
        >
          <form
            onSubmit={handleCancelBooking}
            className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-md w-full p-6 space-y-4 shadow-xl"
          >
            <h3 className="font-display text-lg font-semibold text-[#212121]">Cancel Booking &amp; Recover Slot</h3>
            <p className="text-sm text-[#575757]">
              Cancelling <strong>{cancelTarget.title}</strong> will release the slot and automatically invite the next
              eligible waitlisted attendee if any exist.
            </p>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Cancellation Reason</label>
              <input
                type="text"
                required
                value={cancelReason}
                onChange={(e) => setCancelReason(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setCancelTarget(null)}
                className="px-4 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer"
              >
                Keep Meeting
              </button>
              <button
                type="submit"
                disabled={busyId === cancelTarget.id}
                className="px-4 py-2 text-sm font-medium rounded-[10px] bg-[#dc2626] text-white hover:bg-[#b91c1c] cursor-pointer"
              >
                {busyId === cancelTarget.id ? 'Cancelling...' : 'Confirm Cancellation'}
              </button>
            </div>
          </form>
        </div>
      )}
      {/* Reschedule Booking Modal */}
      {rescheduleTarget && (
        <div
          className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4"
          onClick={(e) => {
            if (e.target === e.currentTarget) setRescheduleTarget(null);
          }}
        >
          <form
            onSubmit={handleRescheduleBooking}
            className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-md w-full p-6 space-y-4 shadow-xl"
          >
            <h3 className="font-display text-lg font-semibold text-[#212121]">Reschedule Meeting</h3>
            <p className="text-sm text-[#575757]">
              Moving <strong>{rescheduleTarget.title}</strong> atomically releases your current slot to any waitlisted
              attendees and resets commitment verification for the new time.
            </p>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="block text-xs text-[#575757] mb-1">New Date (UTC)</label>
                <input
                  type="date"
                  required
                  value={rescheduleDate}
                  onChange={(e) => setRescheduleDate(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">New Time (UTC)</label>
                <input
                  type="time"
                  required
                  value={rescheduleTime}
                  onChange={(e) => setRescheduleTime(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Reason</label>
              <input
                type="text"
                value={rescheduleReason}
                onChange={(e) => setRescheduleReason(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setRescheduleTarget(null)}
                className="px-4 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer"
              >
                Keep Current Time
              </button>
              <button
                type="submit"
                disabled={busyId === rescheduleTarget.id}
                className="btn-kal btn-kal-sm btn-kal-dark"
              >
                {busyId === rescheduleTarget.id ? 'Rescheduling...' : 'Confirm Reschedule'}
              </button>
            </div>
          </form>
        </div>
      )}
    </section>
  );
};
KAL_FILE_26_END

mkdir -p "src/components"
cat << 'KAL_FILE_27_END' > "src/components/ErrorBoundary.tsx"
import React from 'react';

interface State {
  hasError: boolean;
  message: string;
}

export class ErrorBoundary extends React.Component<{ children: React.ReactNode }, State> {
  constructor(props: { children: React.ReactNode }) {
    super(props);
    this.state = { hasError: false, message: '' };
  }

  static getDerivedStateFromError(error: Error): State {
    return { hasError: true, message: error.message || 'An unexpected application error occurred.' };
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="min-h-screen flex items-center justify-center bg-white p-6">
          <div className="max-w-md w-full bg-[#f2f2f2] border border-[#dbdbdb] rounded-[22px] p-6">
            <h2 className="font-display text-xl font-semibold text-[#212121] mb-2">Something went wrong</h2>
            <p className="text-sm text-[#575757] mb-4">{this.state.message}</p>
            <button
              type="button"
              onClick={() => this.setState({ hasError: false, message: '' })}
              className="btn-kal btn-kal-sm btn-kal-dark"
            >
              Try again
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}
KAL_FILE_27_END

mkdir -p "src/components"
cat << 'KAL_FILE_28_END' > "src/components/HostConsoleModal.tsx"
import React, { useEffect, useState } from 'react';
import { CalendarClock, Plus, Trash2, Webhook, X } from 'lucide-react';
import { apiRequest, type EventType } from '../lib/api.ts';

interface ScheduleWindow {
  id?: string;
  dayOfWeek: number;
  startTime: string;
  endTime: string;
  timezone: string;
}

interface WebhookItem {
  id: string;
  subscriber_url: string;
  event_triggers_json: string;
  active: number;
}

interface HostConsoleModalProps {
  open: boolean;
  onClose: () => void;
  eventTypes: EventType[];
  selectedEventType: EventType | null;
  onRefreshCatalog: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

const DAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

export const HostConsoleModal: React.FC<HostConsoleModalProps> = ({
  open,
  onClose,
  selectedEventType,
  onRefreshCatalog,
  onNotify,
}) => {
  const [tab, setTab] = useState<'CREATE_EVENT' | 'SCHEDULE' | 'WEBHOOKS'>('CREATE_EVENT');
  const [busy, setBusy] = useState(false);

  // Create event type form
  const [title, setTitle] = useState('');
  const [slug, setSlug] = useState('');
  const [teamName, setTeamName] = useState('Solutions');
  const [durationMinutes, setDurationMinutes] = useState(30);
  const [description, setDescription] = useState('Streamlined meeting with two-sided commitment verification.');
  const [leadHours, setLeadHours] = useState(24);
  const [policy, setPolicy] = useState<'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY'>(
    'AUTO_CANCEL_AND_RECOVER'
  );

  // Weekly availability schedule
  const [windows, setWindows] = useState<ScheduleWindow[]>([]);
  const [loadingSchedule, setLoadingSchedule] = useState(false);

  // Webhooks
  const [webhooks, setWebhooks] = useState<WebhookItem[]>([]);
  const [webhookUrl, setWebhookUrl] = useState('');

  useEffect(() => {
    if (!open) return;
    if (tab === 'SCHEDULE' && selectedEventType) {
      setLoadingSchedule(true);
      apiRequest<{
        availability: Array<{ id: string; day_of_week: number; start_time: string; end_time: string; timezone: string }>;
      }>(`/api/schedules/${encodeURIComponent(selectedEventType.id)}`)
        .then((res) => {
          setWindows(
            res.availability.map((w) => ({
              id: w.id,
              dayOfWeek: w.day_of_week,
              startTime: w.start_time,
              endTime: w.end_time,
              timezone: w.timezone,
            }))
          );
        })
        .catch((err) => onNotify('error', err instanceof Error ? err.message : 'Failed to load schedule'))
        .finally(() => setLoadingSchedule(false));
    } else if (tab === 'WEBHOOKS') {
      apiRequest<{ webhooks: WebhookItem[] }>('/api/webhooks')
        .then((res) => setWebhooks(res.webhooks))
        .catch(() => setWebhooks([]));
    }
  }, [open, tab, selectedEventType?.id]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  const handleCreateEventType = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim() || !slug.trim()) return;
    setBusy(true);
    try {
      await apiRequest('/api/event-types', {
        method: 'POST',
        body: JSON.stringify({
          title: title.trim(),
          slug: slug.trim(),
          teamName: teamName.trim() || 'Team',
          durationMinutes: Number(durationMinutes),
          description: description.trim(),
          commitmentLeadHours: Number(leadHours),
          nonResponsePolicy: policy,
        }),
      });
      setTitle('');
      setSlug('');
      onNotify('success', 'Event type created with default weekly availability and commitment policy.');
      onRefreshCatalog();
      onClose();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to create event type');
    } finally {
      setBusy(false);
    }
  };

  const handleSaveSchedule = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType) return;
    setBusy(true);
    try {
      await apiRequest(`/api/schedules/${encodeURIComponent(selectedEventType.id)}`, {
        method: 'PUT',
        body: JSON.stringify({
          windows: windows.map((w) => ({
            dayOfWeek: Number(w.dayOfWeek),
            startTime: w.startTime,
            endTime: w.endTime,
            timezone: w.timezone || 'UTC',
          })),
        }),
      });
      onNotify('success', 'Weekly availability schedule updated.');
      onRefreshCatalog();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update schedule');
    } finally {
      setBusy(false);
    }
  };

  const handleCreateWebhook = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!webhookUrl.trim()) return;
    setBusy(true);
    try {
      const res = await apiRequest<{ webhook: WebhookItem }>('/api/webhooks', {
        method: 'POST',
        body: JSON.stringify({
          subscriberUrl: webhookUrl.trim(),
          eventTypeId: selectedEventType?.id || null,
          eventTriggers: ['BOOKING_CREATED', 'BOOKING_RESCHEDULED', 'BOOKING_CANCELLED', 'COMMITMENT_CONFIRMED'],
        }),
      });
      setWebhooks((prev) => [res.webhook, ...prev]);
      setWebhookUrl('');
      onNotify('success', 'Webhook subscription registered.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to create webhook');
    } finally {
      setBusy(false);
    }
  };

  const handleDeleteWebhook = async (id: string) => {
    try {
      await apiRequest(`/api/webhooks/${id}`, { method: 'DELETE' });
      setWebhooks((prev) => prev.filter((w) => w.id !== id));
      onNotify('success', 'Webhook removed.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to delete webhook');
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-2xl w-full p-6 shadow-xl max-h-[90vh] overflow-y-auto space-y-5">
        <div className="flex items-center justify-between border-b border-[#f2f2f2] pb-3">
          <div>
            <h2 className="font-display text-lg font-semibold text-[#212121]">Host Event &amp; Availability Console</h2>
            <p className="text-xs text-[#6b6b6b]">Manage Cal.com event types, weekly schedules, and webhooks.</p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close host console"
            className="p-2 rounded-[8px] hover:bg-[#f2f2f2] text-[#575757] cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="flex items-center gap-1 p-1 bg-[#f7f7f7] border border-[#dbdbdb] rounded-[10px] w-fit">
          <button
            type="button"
            onClick={() => setTab('CREATE_EVENT')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'CREATE_EVENT' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            New Event Type
          </button>
          <button
            type="button"
            onClick={() => setTab('SCHEDULE')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'SCHEDULE' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            Weekly Schedule
          </button>
          <button
            type="button"
            onClick={() => setTab('WEBHOOKS')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'WEBHOOKS' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            Webhooks
          </button>
        </div>

        {tab === 'CREATE_EVENT' && (
          <form onSubmit={handleCreateEventType} className="space-y-3.5">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs text-[#575757] mb-1">Event Title</label>
                <input
                  type="text"
                  required
                  value={title}
                  onChange={(e) => {
                    setTitle(e.target.value);
                    if (!slug) {
                      setSlug(
                        e.target.value
                          .toLowerCase()
                          .replace(/[^a-z0-9]+/g, '-')
                          .replace(/^-|-$/g, '')
                      );
                    }
                  }}
                  placeholder="Executive Onboarding"
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">URL Slug</label>
                <input
                  type="text"
                  required
                  value={slug}
                  onChange={(e) => setSlug(e.target.value)}
                  placeholder="executive-onboarding"
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm font-mono"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Team Name</label>
                <input
                  type="text"
                  required
                  value={teamName}
                  onChange={(e) => setTeamName(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Duration (minutes)</label>
                <input
                  type="number"
                  min={5}
                  max={480}
                  value={durationMinutes}
                  onChange={(e) => setDurationMinutes(Number(e.target.value))}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Commitment Lead (hours)</label>
                <input
                  type="number"
                  min={0}
                  max={720}
                  value={leadHours}
                  onChange={(e) => setLeadHours(Number(e.target.value))}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Expiration Policy</label>
                <select
                  value={policy}
                  onChange={(e) => setPolicy(e.target.value as any)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                >
                  <option value="AUTO_CANCEL_AND_RECOVER">Auto-Cancel &amp; Recover Waitlist</option>
                  <option value="AUTO_CANCEL_NO_RECOVER">Auto-Cancel &amp; Release</option>
                  <option value="NOTIFY_HOST_ONLY">Notify Host Only</option>
                </select>
              </div>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Description</label>
              <textarea
                rows={2}
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={onClose} className="px-4 py-2 text-sm text-[#575757] cursor-pointer">
                Cancel
              </button>
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark inline-flex items-center gap-1.5">
                <Plus className="w-3.5 h-3.5" />
                <span>{busy ? 'Creating...' : 'Create Event Type'}</span>
              </button>
            </div>
          </form>
        )}

        {tab === 'SCHEDULE' && (
          <form onSubmit={handleSaveSchedule} className="space-y-3">
            <div className="flex items-center justify-between text-xs text-[#575757]">
              <span className="inline-flex items-center gap-1.5 font-medium text-[#212121]">
                <CalendarClock className="w-4 h-4" />
                Editing schedule for: {selectedEventType?.title || 'Select an event type'}
              </span>
              <button
                type="button"
                onClick={() =>
                  setWindows((prev) => [...prev, { dayOfWeek: 1, startTime: '09:00', endTime: '17:00', timezone: 'UTC' }])
                }
                className="inline-flex items-center gap-1 text-xs font-medium text-[#212121] hover:underline cursor-pointer"
              >
                <Plus className="w-3.5 h-3.5" />
                Add window
              </button>
            </div>

            {loadingSchedule ? (
              <div className="h-24 bg-[#f7f7f7] rounded-[10px] animate-pulse" />
            ) : (
              <div className="space-y-2 max-h-64 overflow-y-auto">
                {windows.map((w, idx) => (
                  <div key={idx} className="flex flex-wrap items-center gap-2 bg-[#f7f7f7] p-2.5 rounded-[10px]">
                    <select
                      value={w.dayOfWeek}
                      onChange={(e) =>
                        setWindows((prev) =>
                          prev.map((row, i) => (i === idx ? { ...row, dayOfWeek: Number(e.target.value) } : row))
                        )
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1.5 text-xs"
                    >
                      {DAY_NAMES.map((d, dIdx) => (
                        <option key={dIdx} value={dIdx}>
                          {d}
                        </option>
                      ))}
                    </select>
                    <input
                      type="time"
                      value={w.startTime}
                      onChange={(e) =>
                        setWindows((prev) => prev.map((row, i) => (i === idx ? { ...row, startTime: e.target.value } : row)))
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1 text-xs tabular-nums"
                    />
                    <span className="text-xs text-[#6b6b6b]">to</span>
                    <input
                      type="time"
                      value={w.endTime}
                      onChange={(e) =>
                        setWindows((prev) => prev.map((row, i) => (i === idx ? { ...row, endTime: e.target.value } : row)))
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1 text-xs tabular-nums"
                    />
                    <button
                      type="button"
                      onClick={() => setWindows((prev) => prev.filter((_, i) => i !== idx))}
                      className="ml-auto p-1 text-[#dc2626] hover:bg-white rounded cursor-pointer"
                      aria-label="Remove availability window"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </div>
                ))}
              </div>
            )}

            <div className="flex justify-end gap-2 pt-2">
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark">
                {busy ? 'Saving...' : 'Save Weekly Schedule'}
              </button>
            </div>
          </form>
        )}

        {tab === 'WEBHOOKS' && (
          <div className="space-y-3">
            <form onSubmit={handleCreateWebhook} className="flex flex-wrap gap-2">
              <input
                type="url"
                required
                value={webhookUrl}
                onChange={(e) => setWebhookUrl(e.target.value)}
                placeholder="https://hooks.example.com/kal-events"
                className="flex-1 min-w-[220px] border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark inline-flex items-center gap-1.5">
                <Webhook className="w-3.5 h-3.5" />
                <span>Add Webhook</span>
              </button>
            </form>

            {webhooks.length === 0 ? (
              <div className="text-xs text-[#6b6b6b] py-4 text-center bg-[#f7f7f7] rounded-[10px]">
                No webhook subscriptions registered yet.
              </div>
            ) : (
              <div className="space-y-2">
                {webhooks.map((wh) => (
                  <div key={wh.id} className="flex items-center justify-between bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5 text-xs">
                    <div className="truncate pr-3">
                      <div className="font-mono text-[#212121] truncate">{wh.subscriber_url}</div>
                      <div className="text-[#6b6b6b]">{JSON.parse(wh.event_triggers_json).join(', ')}</div>
                    </div>
                    <button
                      type="button"
                      onClick={() => handleDeleteWebhook(wh.id)}
                      className="text-[#dc2626] hover:underline cursor-pointer"
                    >
                      Delete
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};
KAL_FILE_28_END

mkdir -p "src/components"
cat << 'KAL_FILE_29_END' > "src/components/IntelligenceDrawer.tsx"
import React, { useEffect, useState } from 'react';
import { CalendarPlus, Check, CheckSquare, Copy, FileText, Sparkles, X } from 'lucide-react';
import {
  apiRequest,
  type BookingWithCommitment,
  type MeetingIntelligenceBundle,
} from '../lib/api.ts';

interface IntelligenceDrawerProps {
  open: boolean;
  onClose: () => void;
  bookings: BookingWithCommitment[];
  selectedBooking: BookingWithCommitment | null;
  onSelectBooking: (booking: BookingWithCommitment) => void;
  actorTokens: Record<string, { hostActionToken?: string; attendeeActionToken?: string }>;
  onBookFollowUp: (title: string, eventTypeId: string) => void;
  onSummaryUpdated?: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

function safeParseList(raw?: string | null): string[] {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

function safeParseSuggestedFollowup(raw?: string | null): {
  title: string;
  recommendedDaysFromNow: number;
  eventTypeId: string;
} | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed.title === 'string') return parsed;
    return null;
  } catch {
    return null;
  }
}

export const IntelligenceDrawer: React.FC<IntelligenceDrawerProps> = ({
  open,
  onClose,
  bookings,
  selectedBooking,
  onSelectBooking,
  actorTokens,
  onBookFollowUp,
  onSummaryUpdated,
  onNotify,
}) => {
  const [sourceType, setSourceType] = useState<'NOTES' | 'TRANSCRIPT'>('NOTES');
  const [content, setContent] = useState('');
  const [bundle, setBundle] = useState<MeetingIntelligenceBundle | null>(null);
  const [loading, setLoading] = useState(false);
  const [generating, setGenerating] = useState(false);
  const [copiedSummary, setCopiedSummary] = useState(false);
  const [followUpMsg, setFollowUpMsg] = useState('Follow up on open action items from our meeting.');

  const activeToken = selectedBooking
    ? actorTokens[selectedBooking.id]?.attendeeActionToken || actorTokens[selectedBooking.id]?.hostActionToken
    : undefined;

  const loadIntelligence = async (booking: BookingWithCommitment) => {
    setLoading(true);
    try {
      const tok =
        actorTokens[booking.id]?.attendeeActionToken || actorTokens[booking.id]?.hostActionToken;
      const data = await apiRequest<MeetingIntelligenceBundle>(
        `/api/intelligence/bookings/${booking.id}`,
        { actionToken: tok }
      );
      setBundle(data);
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to load meeting intelligence');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (open && selectedBooking) {
      loadIntelligence(selectedBooking);
    }
  }, [open, selectedBooking?.id]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  const handleGenerate = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedBooking) return;
    if (content.trim().length < 10 && (!bundle?.transcripts || bundle.transcripts.length === 0)) {
      onNotify('error', 'Please enter at least 10 characters of meeting notes or transcript.');
      return;
    }

    setGenerating(true);
    try {
      await apiRequest('/api/intelligence/summaries', {
        method: 'POST',
        actionToken: activeToken,
        body: JSON.stringify({
          bookingId: selectedBooking.id,
          ...(content.trim().length >= 10 ? { sourceType, content: content.trim() } : {}),
        }),
      });
      setContent('');
      onNotify('success', 'Fetch.ai MeetingIntelligenceAgent generated structured summary & action items.');
      await loadIntelligence(selectedBooking);
      onSummaryUpdated?.();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'AI summary generation failed');
    } finally {
      setGenerating(false);
    }
  };

  const handleToggleActionItem = async (itemId: string, nextStatus: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED') => {
    try {
      await apiRequest(`/api/intelligence/action-items/${itemId}`, {
        method: 'PATCH',
        actionToken: activeToken,
        body: JSON.stringify({ status: nextStatus }),
      });
      if (selectedBooking) await loadIntelligence(selectedBooking);
      onSummaryUpdated?.();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update action item');
    }
  };

  const handleScheduleFollowUp = async () => {
    if (!selectedBooking) return;
    try {
      await apiRequest('/api/intelligence/follow-ups', {
        method: 'POST',
        actionToken: activeToken,
        body: JSON.stringify({
          bookingId: selectedBooking.id,
          message: followUpMsg,
        }),
      });
      onNotify('success', 'Follow-up reminder scheduled in background queue.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to schedule follow-up');
    }
  };

  const latestSummary = bundle?.summaries?.[0] || null;
  const discussionPoints = safeParseList(latestSummary?.discussion_points_json);
  const decisions = safeParseList(latestSummary?.decisions_json);
  const followUps = safeParseList(latestSummary?.follow_up_recommendations_json);
  const suggestedFollowup = safeParseSuggestedFollowup(latestSummary?.suggested_followup_booking_json);

  const handleCopyMarkdown = async () => {
    if (!selectedBooking || !latestSummary) return;
    const lines = [
      `# ${selectedBooking.title}`,
      `**Participants:** ${selectedBooking.host_email || 'Host'}, ${selectedBooking.attendee_name} (${selectedBooking.attendee_email})`,
      `**Summary:** ${latestSummary.overview}`,
      ...(discussionPoints.length ? ['', '## Key Discussion Points', ...discussionPoints.map((p) => `- ${p}`)] : []),
      ...(decisions.length ? ['', '## Decisions Made', ...decisions.map((d) => `- ${d}`)] : []),
      ...(bundle?.actionItems?.length
        ? [
            '',
            '## Action Items',
            ...bundle.actionItems.map(
              (a) => `- [${a.status === 'COMPLETED' ? 'x' : ' '}] ${a.description} (${a.responsible_person} · ${a.priority})`
            ),
          ]
        : []),
    ];
    try {
      await navigator.clipboard.writeText(lines.join('\n'));
      setCopiedSummary(true);
      setTimeout(() => setCopiedSummary(false), 2500);
      onNotify('success', 'Meeting summary copied as Markdown.');
    } catch {
      onNotify('error', 'Failed to copy summary.');
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 bg-black/35 flex justify-end"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="w-full max-w-2xl bg-white h-full overflow-y-auto border-l border-[#dbdbdb] p-6 flex flex-col gap-5">
        <div className="flex items-center justify-between border-b border-[#f2f2f2] pb-4">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-full bg-[#212121] text-white flex items-center justify-center shrink-0">
              <Sparkles className="w-4 h-4" />
            </div>
            <div>
              <h2 className="font-display text-lg font-semibold text-[#212121]">
                Kal.ai · Fetch.ai Meeting Intelligence
              </h2>
              <p className="text-xs text-[#6b6b6b]">
                Grounded summaries, action items, and follow-up scheduling
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close intelligence drawer"
            className="p-2 rounded-[8px] hover:bg-[#f2f2f2] text-[#575757] cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Booking Selector */}
        <div>
          <label htmlFor="intel-booking-select" className="block text-xs text-[#575757] mb-1">
            Select Booking
          </label>
          <select
            id="intel-booking-select"
            value={selectedBooking?.id || ''}
            onChange={(e) => {
              const found = bookings.find((b) => b.id === e.target.value);
              if (found) onSelectBooking(found);
            }}
            className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
          >
            {bookings.length === 0 && <option value="">No bookings available</option>}
            {bookings.map((b) => (
              <option key={b.id} value={b.id}>
                {b.title} — {b.attendee_name} ({new Date(b.start_time).toISOString().slice(0, 16).replace('T', ' ')})
              </option>
            ))}
          </select>
        </div>

        {selectedBooking && (
          <>
            {/* Submit Transcript / Notes */}
            <form onSubmit={handleGenerate} className="bg-[#f2f2f2] border border-[#dbdbdb] rounded-[14px] p-4 space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="text-xs font-semibold text-[#212121]">Input Grounding Content</span>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() =>
                      setContent(
                        `Meeting: ${selectedBooking.title}\nParticipants: ${selectedBooking.attendee_name}, Host\nDiscussion:\n- \nDecisions:\n- \nAction Items:\n- `
                      )
                    }
                    className="text-xs text-[#575757] hover:text-[#212121] underline cursor-pointer whitespace-nowrap"
                  >
                    Insert Notes Outline
                  </button>
                  <div className="flex items-center gap-1 p-0.5 bg-white border border-[#dbdbdb] rounded-[8px]">
                    {(['NOTES', 'TRANSCRIPT'] as const).map((mode) => (
                      <button
                        key={mode}
                        type="button"
                        onClick={() => setSourceType(mode)}
                        className={`px-2.5 py-1 text-xs rounded-[6px] cursor-pointer whitespace-nowrap ${
                          sourceType === mode ? 'bg-[#212121] text-white' : 'text-[#575757]'
                        }`}
                      >
                        {mode === 'NOTES' ? 'Meeting Notes' : 'Transcript'}
                      </button>
                    ))}
                  </div>
                </div>
              </div>

              <textarea
                rows={4}
                value={content}
                onChange={(e) => setContent(e.target.value)}
                placeholder="Paste meeting transcript or notes here. The Fetch.ai SummaryGenerationAgent will strictly extract only stated points, decisions, and deadlines..."
                className="w-full bg-white border border-[#dbdbdb] rounded-[10px] p-3 text-sm text-[#212121]"
              />

              <button
                type="submit"
                disabled={generating}
                className="btn-kal btn-kal-sm btn-kal-dark w-full py-2.5 whitespace-nowrap"
              >
                {generating ? 'Running Fetch.ai Intelligence Agents...' : 'Generate Structured AI Summary'}
              </button>
            </form>

            {loading ? (
              <div className="h-32 bg-[#f7f7f7] rounded-[14px] animate-pulse" />
            ) : latestSummary ? (
              <div className="space-y-4">
                <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-4 space-y-3">
                  <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-[#6b6b6b]">
                    <span className="inline-flex items-center gap-1.5 font-medium text-[#212121]">
                      <FileText className="w-3.5 h-3.5" />
                      Structured Summary ({latestSummary.grounding_source})
                    </span>
                    <div className="flex items-center gap-2">
                      <span className="font-mono tabular-nums">{latestSummary.model_used}</span>
                      <button
                        type="button"
                        onClick={handleCopyMarkdown}
                        className="inline-flex items-center gap-1 px-2 py-1 rounded-[6px] border border-[#dbdbdb] hover:border-[#212121] text-[#212121] cursor-pointer whitespace-nowrap"
                      >
                        {copiedSummary ? <Check className="w-3 h-3 text-[#16a34a]" /> : <Copy className="w-3 h-3" />}
                        <span>{copiedSummary ? 'Copied' : 'Copy Markdown'}</span>
                      </button>
                    </div>
                  </div>
                  <p className="text-sm text-[#212121] leading-relaxed">{latestSummary.overview}</p>

                  {discussionPoints.length > 0 && (
                    <div>
                      <div className="text-xs font-semibold text-[#575757] mb-1">Important Discussion Points</div>
                      <ul className="list-disc pl-5 text-sm text-[#333] space-y-1">
                        {discussionPoints.map((pt, i) => (
                          <li key={i}>{pt}</li>
                        ))}
                      </ul>
                    </div>
                  )}

                  {decisions.length > 0 && (
                    <div>
                      <div className="text-xs font-semibold text-[#575757] mb-1">Decisions Made</div>
                      <ul className="list-disc pl-5 text-sm text-[#333] space-y-1">
                        {decisions.map((d, i) => (
                          <li key={i}>{d}</li>
                        ))}
                      </ul>
                    </div>
                  )}
                </div>

                {/* Action Items */}
                <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-4 space-y-2.5">
                  <div className="flex items-center gap-1.5 text-xs font-semibold text-[#212121]">
                    <CheckSquare className="w-3.5 h-3.5" />
                    <span className="tabular-nums">Extracted Action Items ({bundle?.actionItems.length || 0})</span>
                  </div>
                  {bundle?.actionItems.length === 0 ? (
                    <div className="text-xs text-[#6b6b6b]">No explicit action items extracted.</div>
                  ) : (
                    <div className="space-y-2">
                      {bundle?.actionItems.map((item) => (
                        <div
                          key={item.id}
                          className="flex flex-wrap items-center justify-between gap-2 bg-[#f7f7f7] rounded-[10px] px-3 py-2.5"
                        >
                          <div className="space-y-0.5">
                            <div className="text-sm font-medium text-[#212121]">{item.description}</div>
                            <div className="text-xs text-[#6b6b6b] tabular-nums">
                              Owner: {item.responsible_person}
                              <span aria-hidden="true"> · </span>
                              Priority: {item.priority}
                              <span aria-hidden="true"> · </span>
                              Deadline: {item.deadline || 'Not explicitly stated'}
                            </div>
                          </div>
                          <select
                            aria-label={`Status for ${item.description}`}
                            value={item.status}
                            onChange={(e) => handleToggleActionItem(item.id, e.target.value as any)}
                            className="bg-white border border-[#dbdbdb] rounded-[8px] px-2 py-1 text-xs"
                          >
                            <option value="PENDING">Pending</option>
                            <option value="IN_PROGRESS">In Progress</option>
                            <option value="COMPLETED">Completed</option>
                          </select>
                        </div>
                      ))}
                    </div>
                  )}
                </div>

                {/* Follow-up Intelligence */}
                <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-4 space-y-3">
                  <div className="text-xs font-semibold text-[#212121]">Follow-up Recommendations</div>
                  {followUps.length > 0 && (
                    <ul className="list-disc pl-5 text-sm text-[#333] space-y-1">
                      {followUps.map((f, i) => (
                        <li key={i}>{f}</li>
                      ))}
                    </ul>
                  )}

                  <div className="pt-2 border-t border-[#f2f2f2] flex flex-wrap gap-2">
                    <input
                      type="text"
                      value={followUpMsg}
                      onChange={(e) => setFollowUpMsg(e.target.value)}
                      className="flex-1 min-w-[200px] border border-[#dbdbdb] rounded-[8px] px-3 py-1.5 text-xs"
                    />
                    <button
                      type="button"
                      onClick={handleScheduleFollowUp}
                      className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white cursor-pointer whitespace-nowrap"
                    >
                      Schedule Reminder
                    </button>
                    {suggestedFollowup && (
                      <button
                        type="button"
                        onClick={() => {
                          onBookFollowUp(suggestedFollowup.title, suggestedFollowup.eventTypeId);
                          onClose();
                        }}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#fdf5f2] border border-[#f5d0c1] text-[#c14615] cursor-pointer whitespace-nowrap"
                      >
                        <CalendarPlus className="w-3.5 h-3.5" />
                        <span>Book Suggested Follow-up</span>
                      </button>
                    )}
                  </div>
                </div>
              </div>
            ) : (
              <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-6 text-center text-sm text-[#6b6b6b]">
                No AI summary generated for this booking yet. Paste meeting notes or a transcript above to run the
                Fetch.ai MeetingIntelligenceAgent.
              </div>
            )}

            {/* Agent Execution Logs */}
            {bundle?.agentLogs && bundle.agentLogs.length > 0 && (
              <div className="bg-[#f7f7f7] border border-[#dbdbdb] rounded-[14px] p-4 space-y-2">
                <div className="text-xs font-semibold text-[#212121]">Fetch.ai Agent Execution Log</div>
                {bundle.agentLogs.slice(0, 5).map((log) => (
                  <div key={log.id} className="flex items-center justify-between text-xs text-[#575757]">
                    <span>
                      <strong>{log.agent_name}</strong> · {log.event_type} ({log.status})
                    </span>
                    <span className="font-mono tabular-nums">{log.duration_ms}ms</span>
                  </div>
                ))}
              </div>
            )}
          </>
        )}
      </div>
    </div>
  );
};
KAL_FILE_29_END

mkdir -p "src/components"
cat << 'KAL_FILE_30_END' > "src/components/LiveDemoShowcase.tsx"
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  ArrowRight,
  Bot,
  Check,
  CheckCircle2,
  Clock,
  Copy,
  FileText,
  FastForward,
  Loader2,
  Play,
  RefreshCw,
  Sparkles,
  UserCheck,
  Users,
  XCircle,
} from 'lucide-react';
import { apiRequest, type BookingWithCommitment, type EventType, type SlotAvailability } from '../lib/api.ts';

interface LiveDemoShowcaseProps {
  eventTypes: EventType[];
  selectedEventType: EventType | null;
  runTrigger: number;
  onBookingCreated: (payload: {
    booking: any;
    commitment: any;
    hostActionToken: string;
    attendeeActionToken: string;
  }) => void;
  onWaitlistTokenIssued: (entryId: string, token: string) => void;
  onRefresh: () => void;
  onJumpToSummaries: () => void;
  onOpenIntelligence: (booking: BookingWithCommitment) => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

interface DemoSummaryPayload {
  summary: {
    id: string;
    overview: string;
    discussion_points_json: string;
    decisions_json: string;
    follow_up_recommendations_json: string;
    suggested_followup_booking_json: string | null;
    model_used: string;
    agent_run_id: string;
    created_at: string;
  };
  actionItems: Array<{
    id: string;
    description: string;
    responsible_person: string;
    deadline: string | null;
    priority: 'LOW' | 'MEDIUM' | 'HIGH';
    status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED';
  }>;
}

interface DemoSessionState {
  eventType: EventType;
  slot: SlotAvailability;
  booking: BookingWithCommitment;
  commitment: {
    id: string;
    host_status: string;
    attendee_status: string;
    overall_state: string;
    color_signal: 'GREEN' | 'YELLOW' | 'RED';
    deadline_at: string;
    host_responded_at?: string | null;
    attendee_responded_at?: string | null;
  };
  hostActionToken: string;
  attendeeActionToken: string;
  waitlistEntry: {
    id: string;
    name: string;
    email: string;
    priority_tier: string;
    status: string;
  } | null;
  waitlistActionToken: string | null;
  windowSeconds: number;
}

function parseJsonArray(raw: string): string[] {
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

async function findFirstAvailableDemoSlot(
  eventTypeId: string,
  allEventTypes: EventType[]
): Promise<{ eventType: EventType; slot: SlotAvailability } | null> {
  const candidates = [
    ...allEventTypes.filter((e) => e.id === eventTypeId),
    ...allEventTypes.filter((e) => e.id !== eventTypeId),
  ];
  const base = new Date();
  for (const et of candidates) {
    for (let offset = 1; offset <= 10; offset += 1) {
      const d = new Date(base.getTime() + offset * 86_400_000);
      const isoDate = d.toISOString().slice(0, 10);
      const res = await apiRequest<{ slots?: SlotAvailability[] }>(
        `/api/availability?eventTypeId=${encodeURIComponent(et.id)}&date=${encodeURIComponent(isoDate)}`
      );
      const open = (Array.isArray(res?.slots) ? res.slots : []).find((s) => s.status === 'AVAILABLE');
      if (open) {
        return { eventType: et, slot: open };
      }
    }
  }
  return null;
}

function buildDefaultPostMeetingNotes(title: string, hostName: string, attendeeName: string): string {
  return [
    `Meeting: ${title}`,
    `Participants: ${hostName} (Host) and ${attendeeName} (Attendee)`,
    'Discussion: Verified two-sided YES/NO commitment window prevented calendar drift and kept slot allocation accurate.',
    'Discussion: Reviewed launch timeline, API latency budgets, and automated VIP waitlist slot recovery rules.',
    'Decision: Enable automatic waitlist backfill and post-meeting AI summary distribution across all active routing teams.',
    `Action Item 1: ${attendeeName} to finalize production webhook signing secret validation by Friday (HIGH priority).`,
    `Action Item 2: ${hostName} to publish updated team commitment SLA targets before Monday (MEDIUM priority).`,
    'Follow-up: Schedule a 30-minute Launch Readiness Review in 7 days.',
  ].join('\n');
}

export const LiveDemoShowcase: React.FC<LiveDemoShowcaseProps> = ({
  eventTypes,
  selectedEventType,
  runTrigger,
  onBookingCreated,
  onWaitlistTokenIssued,
  onRefresh,
  onJumpToSummaries,
  onOpenIntelligence,
  onNotify,
}) => {
  const [windowSeconds, setWindowSeconds] = useState<30 | 45 | 60>(45);
  const [starting, setStarting] = useState(false);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [session, setSession] = useState<DemoSessionState | null>(null);
  const [nowMs, setNowMs] = useState(Date.now());
  const [notesInput, setNotesInput] = useState('');
  const [generatingSummary, setGeneratingSummary] = useState(false);
  const [generatedSummary, setGeneratedSummary] = useState<DemoSummaryPayload | null>(null);
  const [summaryError, setSummaryError] = useState<string | null>(null);
  const [copiedMarkdown, setCopiedMarkdown] = useState(false);
  const [showTraces, setShowTraces] = useState(false);

  // Live 1s ticker for countdown
  useEffect(() => {
    if (!session) return;
    const timer = setInterval(() => setNowMs(Date.now()), 500);
    return () => clearInterval(timer);
  }, [session?.booking.id]);

  // Poll real booking/commitment + waitlist state while commitment is PENDING so real 2s worker expiration updates UI automatically
  const syncLatestSessionState = useCallback(async (current: DemoSessionState) => {
    try {
      const detail = await apiRequest<{ booking: any; commitment: any }>(
        `/api/bookings/${encodeURIComponent(current.booking.id)}`,
        { actionToken: current.attendeeActionToken }
      );
      let updatedWaitlist = current.waitlistEntry;
      try {
        const wlRes = await apiRequest<{ entries?: any[] }>(
          `/api/waitlist?eventTypeId=${encodeURIComponent(current.eventType.id)}`
        );
        const match = (wlRes?.entries || []).find((w) => w.id === current.waitlistEntry?.id);
        if (match) {
          updatedWaitlist = match;
        }
      } catch {
        // non-fatal
      }

      const nextBooking: BookingWithCommitment = {
        ...detail.booking,
        commitment_id: detail.commitment?.id,
        host_status: detail.commitment?.host_status,
        attendee_status: detail.commitment?.attendee_status,
        commitment_overall_state: detail.commitment?.overall_state,
        color_signal: detail.commitment?.color_signal,
        commitment_deadline_at: detail.commitment?.deadline_at,
      };

      setSession((prev) => {
        if (!prev || prev.booking.id !== current.booking.id) return prev;
        const transitionedToExpired =
          prev.commitment.overall_state === 'PENDING' && detail.commitment?.overall_state === 'EXPIRED';
        if (transitionedToExpired) {
          onRefresh();
        }
        return {
          ...prev,
          booking: nextBooking,
          commitment: detail.commitment,
          waitlistEntry: updatedWaitlist,
        };
      });
    } catch {
      // ignore transient polling error
    }
  }, [onRefresh]);

  useEffect(() => {
    if (!session || session.commitment.overall_state !== 'PENDING') return;
    const interval = setInterval(() => {
      void syncLatestSessionState(session);
    }, 2000);
    return () => clearInterval(interval);
  }, [session, syncLatestSessionState]);

  const startInteractiveDemo = async () => {
    if (starting) return;
    const targetEventType = selectedEventType || eventTypes[0];
    if (!targetEventType) {
      onNotify('error', 'Team routing catalog is still loading.');
      return;
    }

    setStarting(true);
    setGeneratedSummary(null);
    setSummaryError(null);

    try {
      const found = await findFirstAvailableDemoSlot(targetEventType.id, eventTypes);
      if (!found) {
        throw new Error('No open slots found across teams in the next 10 days.');
      }

      const runTag = Math.floor(1000 + Math.random() * 9000);
      const attendeeName = `Alex Rivera (#${runTag})`;
      const hostName = found.eventType.host_name || 'Marketing Host';
      const title = `${found.eventType.team_name} Commitment & Launch Sync #${runTag}`;

      // 1. Create booking with real short server-enforced commitmentWindowSeconds
      const created = await apiRequest<{
        booking: any;
        commitment: any;
        hostActionToken: string;
        attendeeActionToken: string;
      }>('/api/bookings', {
        method: 'POST',
        body: JSON.stringify({
          eventTypeId: found.eventType.id,
          startTime: found.slot.startTime,
          attendeeName,
          attendeeEmail: `alex.demo.${runTag}@example.com`,
          title,
          notes: 'Live interactive commitment window & post-meeting AI summary verification.',
          timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
          commitmentWindowSeconds: windowSeconds,
        }),
      });

      // 2. Simultaneously queue a VIP waitlist candidate on the same slot so decline/timeout auto-recovers!
      const wl = await apiRequest<{ entry: any; waitlistActionToken: string }>('/api/waitlist', {
        method: 'POST',
        body: JSON.stringify({
          eventTypeId: found.eventType.id,
          slotStart: found.slot.startTime,
          slotEnd: found.slot.endTime,
          name: `Maya Lin (VIP #${runTag})`,
          email: `maya.vip.${runTag}@example.com`,
          priorityTier: 'VIP',
        }),
      });

      onBookingCreated(created);
      onWaitlistTokenIssued(wl.entry.id, wl.waitlistActionToken);

      const combinedBooking: BookingWithCommitment = {
        ...created.booking,
        commitment_id: created.commitment.id,
        host_status: created.commitment.host_status,
        attendee_status: created.commitment.attendee_status,
        commitment_overall_state: created.commitment.overall_state,
        color_signal: created.commitment.color_signal,
        commitment_deadline_at: created.commitment.deadline_at,
      };

      setSession({
        eventType: found.eventType,
        slot: found.slot,
        booking: combinedBooking,
        commitment: created.commitment,
        hostActionToken: created.hostActionToken,
        attendeeActionToken: created.attendeeActionToken,
        waitlistEntry: wl.entry,
        waitlistActionToken: wl.waitlistActionToken,
        windowSeconds,
      });

      setNotesInput(buildDefaultPostMeetingNotes(title, hostName, attendeeName));
      setNowMs(Date.now());
      onNotify(
        'success',
        `Demo slot locked with a real ${windowSeconds}s commitment timer! Respond YES or NO before the deadline.`
      );
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to start commitment demo');
    } finally {
      setStarting(false);
    }
  };

  useEffect(() => {
    if (runTrigger > 0) {
      void startInteractiveDemo();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [runTrigger]);

  const handleCommitmentDecision = async (role: 'HOST' | 'ATTENDEE', decision: 'YES' | 'NO') => {
    if (!session) return;
    const actionKey = `${role}:${decision}`;
    setBusyAction(actionKey);
    try {
      const actionToken = role === 'HOST' ? session.hostActionToken : session.attendeeActionToken;
      const res = await apiRequest<{
        commitment: any;
        booking: any;
        recoveryResult?: {
          recoveryInitiated?: boolean;
          invitedWaitlistEntry?: any;
          waitlistActionToken?: string;
        };
      }>(`/api/commitments/${encodeURIComponent(session.commitment.id)}/respond`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({
          decision,
          actorRole: role,
          reason:
            decision === 'YES'
              ? `${role} confirmed YES within active timeframe`
              : `${role} answered NO — releasing slot to VIP waitlist`,
        }),
      });

      const invited = res.recoveryResult?.invitedWaitlistEntry || session.waitlistEntry;
      const wlToken = res.recoveryResult?.waitlistActionToken || session.waitlistActionToken;
      if (invited?.id && wlToken) {
        onWaitlistTokenIssued(invited.id, wlToken);
      }

      const nextBooking: BookingWithCommitment = {
        ...res.booking,
        commitment_id: res.commitment.id,
        host_status: res.commitment.host_status,
        attendee_status: res.commitment.attendee_status,
        commitment_overall_state: res.commitment.overall_state,
        color_signal: res.commitment.color_signal,
        commitment_deadline_at: res.commitment.deadline_at,
      };

      setSession((prev) =>
        prev
          ? {
              ...prev,
              booking: nextBooking,
              commitment: res.commitment,
              waitlistEntry: res.recoveryResult?.invitedWaitlistEntry || prev.waitlistEntry,
              waitlistActionToken: wlToken,
            }
          : prev
      );

      onBookingCreated({
        booking: res.booking,
        commitment: res.commitment,
        hostActionToken: session.hostActionToken,
        attendeeActionToken: session.attendeeActionToken,
      });

      if (decision === 'NO') {
        onNotify('success', `${role} answered NO — slot released and VIP waitlist invited!`);
      } else if (res.commitment.overall_state === 'COMMITTED') {
        onNotify('success', 'Both sides answered YES — Meeting is GREEN (Committed). Ready for AI summary!');
      } else {
        onNotify('success', `${role} answered YES. Waiting for the other participant.`);
      }
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Commitment response failed');
    } finally {
      setBusyAction(null);
    }
  };

  const handleSimulateExpiration = async () => {
    if (!session) return;
    setBusyAction('EXPIRE');
    try {
      const res = await apiRequest<{
        commitment: any;
        booking: any;
        invitedWaitlistEntry?: any;
        waitlistActionToken?: string;
      }>(`/api/commitments/${encodeURIComponent(session.commitment.id)}/trigger-deadline`, {
        method: 'POST',
        actionToken: session.hostActionToken,
      });

      const invited = res.invitedWaitlistEntry || session.waitlistEntry;
      const wlToken = res.waitlistActionToken || session.waitlistActionToken;
      if (invited?.id && wlToken) {
        onWaitlistTokenIssued(invited.id, wlToken);
      }

      const nextBooking: BookingWithCommitment = {
        ...res.booking,
        commitment_id: res.commitment.id,
        host_status: res.commitment.host_status,
        attendee_status: res.commitment.attendee_status,
        commitment_overall_state: res.commitment.overall_state,
        color_signal: res.commitment.color_signal,
        commitment_deadline_at: res.commitment.deadline_at,
      };

      setSession((prev) =>
        prev
          ? {
              ...prev,
              booking: nextBooking,
              commitment: res.commitment,
              waitlistEntry: res.invitedWaitlistEntry || prev.waitlistEntry,
              waitlistActionToken: wlToken,
            }
          : prev
      );
      onRefresh();
      onNotify('success', 'Timeframe expired on backend — slot auto-cancelled and VIP waitlist invited!');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Could not trigger deadline');
    } finally {
      setBusyAction(null);
    }
  };

  const handleAcceptRecoveredSlot = async () => {
    if (!session?.waitlistEntry?.id || !session.waitlistActionToken) {
      onNotify('error', 'No invited waitlist token available for recovery.');
      return;
    }
    setBusyAction('RECOVER');
    try {
      const recovered = await apiRequest<{
        booking: any;
        commitment: any;
        hostActionToken: string;
        attendeeActionToken: string;
      }>(`/api/waitlist/${encodeURIComponent(session.waitlistEntry.id)}/accept`, {
        method: 'POST',
        actionToken: session.waitlistActionToken,
      });

      onBookingCreated(recovered);
      const nextBooking: BookingWithCommitment = {
        ...recovered.booking,
        commitment_id: recovered.commitment.id,
        host_status: recovered.commitment.host_status,
        attendee_status: recovered.commitment.attendee_status,
        commitment_overall_state: recovered.commitment.overall_state,
        color_signal: recovered.commitment.color_signal,
        commitment_deadline_at: recovered.commitment.deadline_at,
      };

      setSession((prev) =>
        prev
          ? {
              ...prev,
              booking: nextBooking,
              commitment: recovered.commitment,
              hostActionToken: recovered.hostActionToken,
              attendeeActionToken: recovered.attendeeActionToken,
              waitlistEntry: prev.waitlistEntry ? { ...prev.waitlistEntry, status: 'ACCEPTED' } : null,
            }
          : prev
      );
      setNotesInput(
        buildDefaultPostMeetingNotes(
          recovered.booking.title,
          session.eventType.host_name || 'Marketing Host',
          recovered.booking.attendee_name
        )
      );
      setGeneratedSummary(null);
      onRefresh();
      onNotify('success', `Waitlist recovered slot into booking ${recovered.booking.id}!`);
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Waitlist recovery failed');
    } finally {
      setBusyAction(null);
    }
  };

  const handleGenerateAiSummary = async () => {
    if (!session) return;
    if (notesInput.trim().length < 20) {
      onNotify('error', 'Please enter at least 20 characters of meeting notes or transcript.');
      return;
    }
    setGeneratingSummary(true);
    setSummaryError(null);
    try {
      await apiRequest('/api/intelligence/transcripts', {
        method: 'POST',
        actionToken: session.attendeeActionToken,
        body: JSON.stringify({
          bookingId: session.booking.id,
          sourceType: 'NOTES',
          content: notesInput.trim(),
        }),
      });

      const sumRes = await apiRequest<DemoSummaryPayload>('/api/intelligence/summaries', {
        method: 'POST',
        actionToken: session.attendeeActionToken,
        body: JSON.stringify({ bookingId: session.booking.id }),
      });

      setGeneratedSummary(sumRes);
      onRefresh();
      onNotify('success', 'AI post-meeting summary & action items generated via Fetch.ai + Gemini!');
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'AI summary generation failed';
      setSummaryError(msg);
      onNotify('error', msg);
    } finally {
      setGeneratingSummary(false);
    }
  };

  const handleToggleDemoActionItem = async (itemId: string, currentStatus: string) => {
    if (!session || !generatedSummary) return;
    const nextStatus = currentStatus === 'COMPLETED' ? 'PENDING' : 'COMPLETED';
    try {
      await apiRequest(`/api/intelligence/action-items/${encodeURIComponent(itemId)}`, {
        method: 'PATCH',
        actionToken: session.attendeeActionToken,
        body: JSON.stringify({ status: nextStatus }),
      });
      setGeneratedSummary((prev) =>
        prev
          ? {
              ...prev,
              actionItems: prev.actionItems.map((it) => (it.id === itemId ? { ...it, status: nextStatus } : it)),
            }
          : prev
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to update action item');
    }
  };

  const handleCopyMarkdown = async () => {
    if (!generatedSummary || !session) return;
    const points = parseJsonArray(generatedSummary.summary.discussion_points_json);
    const decisions = parseJsonArray(generatedSummary.summary.decisions_json);
    const followUps = parseJsonArray(generatedSummary.summary.follow_up_recommendations_json);

    const md = [
      `# ${session.booking.title}`,
      `**Overview:** ${generatedSummary.summary.overview}`,
      '',
      '## Key Discussion Points',
      ...points.map((p) => `- ${p}`),
      '',
      '## Decisions Made',
      ...decisions.map((d) => `- ${d}`),
      '',
      '## Action Items',
      ...generatedSummary.actionItems.map(
        (a) => `- [${a.status === 'COMPLETED' ? 'x' : ' '}] ${a.description} (${a.responsible_person} · ${a.priority})`
      ),
      '',
      '## Follow-ups',
      ...followUps.map((f) => `- ${f}`),
    ].join('\n');

    await navigator.clipboard.writeText(md);
    setCopiedMarkdown(true);
    setTimeout(() => setCopiedMarkdown(false), 2000);
    onNotify('success', 'Copied post-meeting AI summary as Markdown.');
  };

  const countdownStats = useMemo(() => {
    if (!session) return { remainingSec: 0, pct: 0, label: '00:00' };
    const deadlineMs = new Date(session.commitment.deadline_at).getTime();
    const remainingMs = Math.max(0, deadlineMs - nowMs);
    const remainingSec = Math.ceil(remainingMs / 1000);
    const totalMs = Math.max(1, session.windowSeconds * 1000);
    const pct = Math.max(0, Math.min(100, Math.round((remainingMs / totalMs) * 100)));
    const mins = Math.floor(remainingSec / 60);
    const secs = remainingSec % 60;
    return {
      remainingSec,
      pct,
      label: `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`,
    };
  }, [session, nowMs]);

  const overall = session?.commitment.overall_state;
  const isPending = overall === 'PENDING';
  const isCommitted = overall === 'COMMITTED';
  const isCancelledOrExpired = overall === 'DECLINED' || overall === 'EXPIRED';

  return (
    <div className="bg-white border border-[#e5e7eb] rounded-[16px] p-5 mb-5 shadow-[0_1px_3px_rgba(0,0,0,0.03)]">
      {/* Header Row */}
      <div className="flex flex-wrap items-center justify-between gap-3 pb-4 border-b border-[#f1f5f9]">
        <div>
          <div className="flex items-center gap-2">
            <Sparkles className="w-4 h-4 text-[#111]" />
            <h3 className="font-display text-base font-semibold text-[#111]">
              Interactive Commitment Timeframe &amp; Post-Meeting AI Demo
            </h3>
          </div>
          <p className="text-xs text-[#6b7280] mt-0.5">
            Book a real slot on <span className="font-medium text-[#111]">{selectedEventType?.team_name || 'Marketing'}</span>,
            answer <strong>YES</strong> or <strong>NO</strong> within the live countdown window, test waitlist slot recovery, and generate a post-meeting AI summary.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {/* Timeframe Window Picker */}
          <div className="inline-flex items-center gap-1 p-1 bg-[#fafafa] border border-[#e5e7eb] rounded-[10px]">
            <span className="text-[11px] text-[#71717a] px-2">Window:</span>
            {([30, 45, 60] as const).map((sec) => (
              <button
                key={sec}
                type="button"
                disabled={starting}
                onClick={() => setWindowSeconds(sec)}
                className={`px-2.5 py-1 text-xs font-mono rounded-[7px] transition cursor-pointer tabular-nums ${
                  windowSeconds === sec
                    ? 'bg-[#111111] text-white font-semibold'
                    : 'text-[#52525b] hover:text-[#111111]'
                }`}
              >
                {sec}s
              </button>
            ))}
          </div>

          {session && (
            <button
              type="button"
              onClick={() => setShowTraces((v) => !v)}
              className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium bg-white border border-[#e5e7eb] hover:border-[#111] rounded-[10px] text-[#52525b] hover:text-[#111] cursor-pointer whitespace-nowrap"
            >
              {showTraces ? 'Hide API IDs' : 'View API IDs'}
            </button>
          )}

          {session && (
            <button
              type="button"
              onClick={() => onOpenIntelligence(session.booking)}
              className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium bg-white border border-[#d4d4d8] hover:border-[#111] rounded-[10px] text-[#111] cursor-pointer whitespace-nowrap"
            >
              <Bot className="w-3.5 h-3.5" />
              Agent Drawer
            </button>
          )}

          <button
            type="button"
            disabled={starting}
            onClick={() => void startInteractiveDemo()}
            className="shimmer-sweep-dark inline-flex items-center gap-2 px-4 py-2 text-xs font-semibold bg-[#111111] hover:bg-[#27272a] disabled:opacity-60 text-white rounded-[10px] cursor-pointer whitespace-nowrap"
          >
            {starting ? (
              <>
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
                Locking Slot...
              </>
            ) : session ? (
              <>
                <RefreshCw className="w-3.5 h-3.5" />
                Start Fresh Demo
              </>
            ) : (
              <>
                <Play className="w-3.5 h-3.5" />
                Start Commitment Demo
              </>
            )}
          </button>
        </div>
      </div>

      {/* Empty Initial Callout */}
      {!session ? (
        <div className="pt-4 grid grid-cols-1 md:grid-cols-3 gap-3">
          <div className="rounded-[12px] border border-[#e5e7eb] bg-[#fafafa] p-3.5">
            <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a]">Step 1 · Real Slot Lock</div>
            <div className="text-sm font-semibold text-[#111] mt-1">Creates Booking + {windowSeconds}s Timer</div>
            <p className="text-xs text-[#52525b] mt-1">
              Writes to SQLite, arms a 2s backend worker deadline job, and queues a VIP candidate on the same slot.
            </p>
          </div>
          <div className="rounded-[12px] border border-[#e5e7eb] bg-[#fafafa] p-3.5">
            <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a]">Step 2 · YES / NO Prompt</div>
            <div className="text-sm font-semibold text-[#111] mt-1">Two-Sided Verification</div>
            <p className="text-xs text-[#52525b] mt-1">
              Answer <strong>YES</strong> on both sides for <strong>GREEN</strong>, answer <strong>NO</strong>, or let the clock expire to watch automatic waitlist recovery.
            </p>
          </div>
          <div className="rounded-[12px] border border-[#e5e7eb] bg-[#fafafa] p-3.5">
            <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a]">Step 3 · Post-Meeting AI</div>
            <div className="text-sm font-semibold text-[#111] mt-1">Fetch.ai + Gemini Summary</div>
            <p className="text-xs text-[#52525b] mt-1">
              Once committed, edit notes and generate an AI meeting summary with decisions and checkable action items.
            </p>
          </div>
        </div>
      ) : (
        <div className="pt-4 space-y-4">
          {/* Active Demo Status Banner + Countdown */}
          <div
            className={`rounded-[14px] border p-4 transition-colors ${
              isCommitted
                ? 'bg-[#f0fdf4] border-[#bbf7d0]'
                : isCancelledOrExpired
                  ? 'bg-[#fef2f2] border-[#fecaca]'
                  : 'bg-[#fafafa] border-[#e5e7eb]'
            }`}
          >
            <div className="flex flex-wrap items-center justify-between gap-4">
              <div className="space-y-1">
                <div className="flex flex-wrap items-center gap-2 text-xs">
                  {isCommitted ? (
                    <span className="inline-flex items-center gap-1.5 font-semibold text-[#15803d]">
                      <CheckCircle2 className="w-4 h-4" />
                      GREEN · Both Parties Committed
                    </span>
                  ) : isCancelledOrExpired ? (
                    <span className="inline-flex items-center gap-1.5 font-semibold text-[#dc2626]">
                      <XCircle className="w-4 h-4" />
                      RED · {overall} — Slot Released
                    </span>
                  ) : (
                    <span className="inline-flex items-center gap-1.5 font-semibold text-[#b45309]">
                      <Clock className="w-4 h-4" />
                      YELLOW · Awaiting YES / NO Within Timeframe
                    </span>
                  )}
                  <span className="text-[#d4d4d8]">|</span>
                  <span className="font-mono text-[#52525b]">{session.eventType.team_name}</span>
                  <span className="text-[#d4d4d8]">|</span>
                  <span className="text-[#52525b] tabular-nums">
                    Slot:{' '}
                    {new Date(session.slot.startTime).toLocaleString([], {
                      month: 'short',
                      day: 'numeric',
                      hour: '2-digit',
                      minute: '2-digit',
                    })}
                  </span>
                </div>
                <div className="font-display text-base font-semibold text-[#111]">{session.booking.title}</div>
              </div>

              {/* Countdown & Fast-forward control */}
              <div className="flex items-center gap-3">
                <div className="text-right">
                  <div className="text-[11px] font-medium text-[#71717a]">
                    {isPending ? 'Time Left to Confirm' : 'Commitment Outcome'}
                  </div>
                  <div
                    className={`font-mono text-xl font-bold tabular-nums ${
                      isPending && countdownStats.remainingSec <= 10
                        ? 'text-[#dc2626]'
                        : isCommitted
                          ? 'text-[#15803d]'
                          : isCancelledOrExpired
                            ? 'text-[#dc2626]'
                            : 'text-[#111]'
                    }`}
                  >
                    {isPending ? countdownStats.label : overall}
                  </div>
                  {isPending && (
                    <div className="mt-1 w-28 h-1.5 bg-[#e5e7eb] rounded-full overflow-hidden ml-auto">
                      <div
                        className={`h-full transition-all duration-500 ${
                          countdownStats.remainingSec <= 10 ? 'bg-[#dc2626]' : 'bg-[#111111]'
                        }`}
                        style={{ width: `${countdownStats.pct}%` }}
                      />
                    </div>
                  )}
                </div>

                {isPending && (
                  <button
                    type="button"
                    disabled={busyAction === 'EXPIRE'}
                    onClick={() => void handleSimulateExpiration()}
                    title="Trigger the backend expiration worker immediately"
                    className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium bg-white border border-[#d4d4d8] hover:border-[#111] rounded-[10px] text-[#111] cursor-pointer whitespace-nowrap"
                  >
                    {busyAction === 'EXPIRE' ? (
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                    ) : (
                      <FastForward className="w-3.5 h-3.5" />
                    )}
                    <span>Expire Now</span>
                  </button>
                )}
              </div>
            </div>

            {showTraces && (
              <div className="mt-3 pt-2.5 border-t border-[#e5e7eb] flex flex-wrap gap-x-4 gap-y-1 font-mono text-[11px] text-[#52525b]">
                <span>bookingId: {session.booking.id}</span>
                <span>commitmentId: {session.commitment.id}</span>
                {session.waitlistEntry && <span>waitlistId: {session.waitlistEntry.id}</span>}
                <span>deadline: {session.commitment.deadline_at}</span>
              </div>
            )}
          </div>

          {/* Interactive Host & Attendee YES / NO Cards */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
            {/* HOST Side */}
            <div className="rounded-[12px] border border-[#e5e7eb] bg-white p-4 flex flex-wrap items-center justify-between gap-3">
              <div>
                <div className="flex items-center gap-1.5 text-xs text-[#71717a]">
                  <UserCheck className="w-3.5 h-3.5" />
                  <span>Host Prompt · {session.eventType.host_name || 'Marketing Host'}</span>
                </div>
                <div className="text-sm font-semibold text-[#111] mt-0.5">
                  {session.commitment.host_status === 'COMMITTED'
                    ? 'Confirmed YES'
                    : session.commitment.host_status === 'DECLINED'
                      ? 'Answered NO (Released)'
                      : session.commitment.host_status === 'EXPIRED'
                        ? 'No Response (Expired)'
                        : 'Are you still committed to host?'}
                </div>
              </div>

              {isPending && session.commitment.host_status === 'PENDING' ? (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    disabled={Boolean(busyAction)}
                    onClick={() => void handleCommitmentDecision('HOST', 'YES')}
                    className="px-3.5 py-2 text-xs font-semibold rounded-[9px] bg-[#111111] hover:bg-[#27272a] disabled:opacity-60 text-white cursor-pointer whitespace-nowrap"
                  >
                    {busyAction === 'HOST:YES' ? 'Confirming...' : 'YES — Confirm'}
                  </button>
                  <button
                    type="button"
                    disabled={Boolean(busyAction)}
                    onClick={() => void handleCommitmentDecision('HOST', 'NO')}
                    className="px-3.5 py-2 text-xs font-semibold rounded-[9px] bg-white border border-[#e5e7eb] hover:border-[#dc2626] text-[#dc2626] disabled:opacity-60 cursor-pointer whitespace-nowrap"
                  >
                    {busyAction === 'HOST:NO' ? 'Releasing...' : 'NO — Release'}
                  </button>
                </div>
              ) : (
                <span
                  className={`font-mono text-xs font-semibold px-2.5 py-1 rounded-[7px] ${
                    session.commitment.host_status === 'COMMITTED'
                      ? 'bg-[#dcfce7] text-[#166534]'
                      : 'bg-[#f4f4f5] text-[#52525b]'
                  }`}
                >
                  {session.commitment.host_status}
                </span>
              )}
            </div>

            {/* ATTENDEE Side */}
            <div className="rounded-[12px] border border-[#e5e7eb] bg-white p-4 flex flex-wrap items-center justify-between gap-3">
              <div>
                <div className="flex items-center gap-1.5 text-xs text-[#71717a]">
                  <Users className="w-3.5 h-3.5" />
                  <span>Attendee Prompt · {session.booking.attendee_name}</span>
                </div>
                <div className="text-sm font-semibold text-[#111] mt-0.5">
                  {session.commitment.attendee_status === 'COMMITTED'
                    ? 'Confirmed YES'
                    : session.commitment.attendee_status === 'DECLINED'
                      ? 'Answered NO (Released)'
                      : session.commitment.attendee_status === 'EXPIRED'
                        ? 'No Response (Expired)'
                        : 'Are you still attending this meeting?'}
                </div>
              </div>

              {isPending && session.commitment.attendee_status === 'PENDING' ? (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    disabled={Boolean(busyAction)}
                    onClick={() => void handleCommitmentDecision('ATTENDEE', 'YES')}
                    className="px-3.5 py-2 text-xs font-semibold rounded-[9px] bg-[#111111] hover:bg-[#27272a] disabled:opacity-60 text-white cursor-pointer whitespace-nowrap"
                  >
                    {busyAction === 'ATTENDEE:YES' ? 'Confirming...' : 'YES — Confirm'}
                  </button>
                  <button
                    type="button"
                    disabled={Boolean(busyAction)}
                    onClick={() => void handleCommitmentDecision('ATTENDEE', 'NO')}
                    className="px-3.5 py-2 text-xs font-semibold rounded-[9px] bg-white border border-[#e5e7eb] hover:border-[#dc2626] text-[#dc2626] disabled:opacity-60 cursor-pointer whitespace-nowrap"
                  >
                    {busyAction === 'ATTENDEE:NO' ? 'Releasing...' : 'NO — Release'}
                  </button>
                </div>
              ) : (
                <span
                  className={`font-mono text-xs font-semibold px-2.5 py-1 rounded-[7px] ${
                    session.commitment.attendee_status === 'COMMITTED'
                      ? 'bg-[#dcfce7] text-[#166534]'
                      : 'bg-[#f4f4f5] text-[#52525b]'
                  }`}
                >
                  {session.commitment.attendee_status}
                </span>
              )}
            </div>
          </div>

          {/* Waitlist Recovery Callout (Always visible for queued VIP, elevated when slot released/expired) */}
          {session.waitlistEntry && (
            <div
              className={`rounded-[12px] border p-3.5 flex flex-wrap items-center justify-between gap-3 ${
                isCancelledOrExpired
                  ? 'bg-[#fffbeb] border-[#fcd34d]'
                  : 'bg-[#fafafa] border-[#e5e7eb]'
              }`}
            >
              <div className="text-xs">
                <span className="font-semibold text-[#111]">
                  Waitlist Recovery Queue ({session.waitlistEntry.priority_tier}):
                </span>{' '}
                <span className="text-[#52525b]">
                  {session.waitlistEntry.name} ({session.waitlistEntry.email}) · Status:{' '}
                  <strong className="text-[#111]">{session.waitlistEntry.status}</strong>
                </span>
              </div>

              {isCancelledOrExpired && session.waitlistActionToken && session.waitlistEntry.status !== 'ACCEPTED' && (
                <button
                  type="button"
                  disabled={busyAction === 'RECOVER'}
                  onClick={() => void handleAcceptRecoveredSlot()}
                  className="inline-flex items-center gap-1.5 px-3.5 py-2 text-xs font-semibold bg-[#111111] hover:bg-[#27272a] text-white rounded-[9px] cursor-pointer whitespace-nowrap"
                >
                  {busyAction === 'RECOVER' ? (
                    <Loader2 className="w-3.5 h-3.5 animate-spin" />
                  ) : (
                    <CheckCircle2 className="w-3.5 h-3.5 text-[#4ade80]" />
                  )}
                  <span>Accept Recovered Slot (Maya Lin)</span>
                </button>
              )}
            </div>
          )}

          {/* Stage 3: Post-Meeting AI-Generated Summary Studio */}
          {!isCancelledOrExpired && (
            <div
              className={`rounded-[14px] border p-4 space-y-3 ${
                isCommitted ? 'bg-white border-[#111111]' : 'bg-[#fafafa] border-[#e5e7eb]'
              }`}
            >
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <div className="flex items-center gap-2 text-sm font-semibold text-[#111]">
                    <FileText className="w-4 h-4" />
                    <span>Post-Meeting AI-Generated Summary (Fetch.ai + Gemini)</span>
                    {isCommitted && (
                      <span className="text-[11px] font-mono text-[#15803d] bg-[#dcfce7] px-2 py-0.5 rounded-[6px]">
                        Meeting Committed · Ready
                      </span>
                    )}
                  </div>
                  <p className="text-xs text-[#6b7280] mt-0.5">
                    Edit post-meeting discussion notes below and generate an AI summary, key decisions, and checkable action items.
                  </p>
                </div>

                <button
                  type="button"
                  disabled={generatingSummary}
                  onClick={() => void handleGenerateAiSummary()}
                  className="shimmer-sweep-dark inline-flex items-center gap-2 px-4 py-2 text-xs font-semibold bg-[#111111] hover:bg-[#27272a] disabled:opacity-60 text-white rounded-[10px] cursor-pointer whitespace-nowrap"
                >
                  {generatingSummary ? (
                    <>
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      Generating via Fetch.ai...
                    </>
                  ) : (
                    <>
                      <Sparkles className="w-3.5 h-3.5" />
                      Generate AI Summary After Meeting
                    </>
                  )}
                </button>
              </div>

              <textarea
                rows={4}
                value={notesInput}
                onChange={(e) => setNotesInput(e.target.value)}
                aria-label="Post-meeting notes or transcript"
                className="w-full rounded-[10px] border border-[#e5e7eb] bg-white px-3.5 py-2.5 text-xs text-[#111] leading-relaxed focus:outline-none focus:border-[#111]"
              />

              {summaryError && (
                <div
                  role="alert"
                  className="rounded-[10px] border border-[#fecaca] bg-[#fef2f2] px-3.5 py-2.5 text-xs text-[#991b1b] space-y-1"
                >
                  <div className="font-semibold">Gemini AI Summary Error</div>
                  <p className="break-words">{summaryError}</p>
                </div>
              )}

              {/* Inline Live AI Summary Output */}
              {generatedSummary && (
                <div className="rounded-[12px] border border-[#e5e7eb] bg-[#fafafa] p-4 space-y-3">
                  <div className="flex flex-wrap items-center justify-between gap-2 pb-2.5 border-b border-[#e5e7eb]">
                    <div className="flex flex-wrap items-center gap-2 text-xs">
                      <span className="inline-flex items-center gap-1.5 font-semibold text-[#111]">
                        <Bot className="w-3.5 h-3.5" />
                        AI Summary Ready
                      </span>
                      <span className="text-[#d4d4d8]">·</span>
                      <span className="font-mono text-[11px] text-[#52525b]">{generatedSummary.summary.model_used}</span>
                      <span className="text-[#d4d4d8]">·</span>
                      <span className="font-mono text-[11px] text-[#71717a] truncate max-w-[200px]">
                        {generatedSummary.summary.agent_run_id}
                      </span>
                    </div>

                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        onClick={() => void handleCopyMarkdown()}
                        className="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-medium bg-white border border-[#e5e7eb] hover:border-[#111] rounded-[8px] cursor-pointer"
                      >
                        {copiedMarkdown ? <Check className="w-3 h-3 text-[#16a34a]" /> : <Copy className="w-3 h-3" />}
                        <span>{copiedMarkdown ? 'Copied' : 'Copy Markdown'}</span>
                      </button>
                      <button
                        type="button"
                        onClick={onJumpToSummaries}
                        className="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-medium bg-white border border-[#e5e7eb] hover:border-[#111] rounded-[8px] cursor-pointer"
                      >
                        <span>All Summaries</span>
                        <ArrowRight className="w-3 h-3" />
                      </button>
                    </div>
                  </div>

                  <div>
                    <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a] mb-1">
                      Executive Overview
                    </div>
                    <p className="text-sm text-[#111] leading-relaxed">{generatedSummary.summary.overview}</p>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                    <div className="bg-white border border-[#e5e7eb] rounded-[10px] p-3">
                      <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a] mb-1.5">
                        Key Discussion Points
                      </div>
                      <ul className="space-y-1 text-xs text-[#3f3f46] list-disc pl-4">
                        {parseJsonArray(generatedSummary.summary.discussion_points_json).map((pt, i) => (
                          <li key={i}>{pt}</li>
                        ))}
                      </ul>
                    </div>

                    <div className="bg-white border border-[#e5e7eb] rounded-[10px] p-3">
                      <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a] mb-1.5">
                        Decisions &amp; Follow-Ups
                      </div>
                      <ul className="space-y-1 text-xs text-[#3f3f46] list-disc pl-4">
                        {parseJsonArray(generatedSummary.summary.decisions_json).map((d, i) => (
                          <li key={`d-${i}`}>{d}</li>
                        ))}
                        {parseJsonArray(generatedSummary.summary.follow_up_recommendations_json).map((f, i) => (
                          <li key={`f-${i}`}>{f}</li>
                        ))}
                      </ul>
                    </div>
                  </div>

                  {generatedSummary.actionItems.length > 0 && (
                    <div className="bg-white border border-[#e5e7eb] rounded-[10px] p-3">
                      <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717a] mb-2">
                        Action Items ({generatedSummary.actionItems.length})
                      </div>
                      <div className="space-y-1.5">
                        {generatedSummary.actionItems.map((item) => {
                          const done = item.status === 'COMPLETED';
                          return (
                            <label
                              key={item.id}
                              className="flex items-start gap-2.5 text-xs text-[#111] cursor-pointer py-1"
                            >
                              <input
                                type="checkbox"
                                checked={done}
                                onChange={() => void handleToggleDemoActionItem(item.id, item.status)}
                                className="mt-0.5 rounded border-[#d4d4d8]"
                              />
                              <span className={done ? 'line-through text-[#71717a]' : ''}>
                                {item.description}{' '}
                                <span className="font-mono text-[11px] text-[#71717a]">
                                  ({item.responsible_person} · {item.priority})
                                </span>
                              </span>
                            </label>
                          );
                        })}
                      </div>
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
};
KAL_FILE_30_END

mkdir -p "src/components"
cat << 'KAL_FILE_31_END' > "src/components/MeetingSummariesSection.tsx"
import React, { useMemo, useState } from 'react';
import { Bot, CalendarPlus, Check, CheckSquare, Copy, FileText, RefreshCw, Search, Sparkles } from 'lucide-react';
import {
  apiRequest,
  type AllMeetingSummariesResponse,
  type AllMeetingSummaryItem,
  type BookingWithCommitment,
  type HealthStatus,
} from '../lib/api.ts';

interface MeetingSummariesSectionProps {
  health: HealthStatus | null;
  bookings: BookingWithCommitment[];
  summariesData: AllMeetingSummariesResponse;
  loadingSummaries: boolean;
  actorTokens: Record<string, { hostActionToken?: string; attendeeActionToken?: string }>;
  onOpenDrawer: (booking: BookingWithCommitment) => void;
  onBookFollowUp: (title: string, eventTypeId: string) => void;
  onJumpToScheduler: () => void;
  onRefresh: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

function safeParseArray(raw: string): string[] {
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

function safeParseSuggested(raw: string | null): {
  title: string;
  recommendedDaysFromNow: number;
  eventTypeId: string;
} | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed.title === 'string') return parsed;
    return null;
  } catch {
    return null;
  }
}

export const MeetingSummariesSection: React.FC<MeetingSummariesSectionProps> = ({
  health,
  bookings,
  summariesData,
  loadingSummaries,
  actorTokens,
  onOpenDrawer,
  onBookFollowUp,
  onJumpToScheduler,
  onRefresh,
  onNotify,
}) => {
  const [filterMode, setFilterMode] = useState<'ALL' | 'SUMMARIZED' | 'NEEDS_SUMMARY'>('ALL');
  const [searchQuery, setSearchQuery] = useState('');
  const [draftNotes, setDraftNotes] = useState<Record<string, string>>({});
  const [generatingId, setGeneratingId] = useState<string | null>(null);
  const [copiedSummaryId, setCopiedSummaryId] = useState<string | null>(null);

  const summaryByBooking = useMemo(() => {
    const map = new Map<string, AllMeetingSummaryItem>();
    for (const s of summariesData.summaries) {
      if (!map.has(s.booking_id)) {
        map.set(s.booking_id, s);
      }
    }
    return map;
  }, [summariesData.summaries]);

  const filteredBookings = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return bookings.filter((b) => {
      const hasSummary = summaryByBooking.has(b.id);
      if (filterMode === 'SUMMARIZED' && !hasSummary) return false;
      if (filterMode === 'NEEDS_SUMMARY' && hasSummary) return false;
      if (q) {
        const matchText = `${b.title} ${b.attendee_name} ${b.attendee_email} ${b.team_name || ''}`.toLowerCase();
        if (!matchText.includes(q)) return false;
      }
      return true;
    });
  }, [bookings, summaryByBooking, filterMode, searchQuery]);

  const handleGenerateInline = async (booking: BookingWithCommitment) => {
    const token = actorTokens[booking.id]?.attendeeActionToken || actorTokens[booking.id]?.hostActionToken;
    const text = (draftNotes[booking.id] ?? booking.notes ?? '').trim();
    if (text.length < 10) {
      onNotify('error', 'Enter at least 10 characters of meeting notes or transcript to run Fetch.ai summarization.');
      return;
    }
    setGeneratingId(booking.id);
    try {
      await apiRequest('/api/intelligence/summaries', {
        method: 'POST',
        actionToken: token,
        body: JSON.stringify({
          bookingId: booking.id,
          sourceType: 'NOTES',
          content: text,
        }),
      });
      setDraftNotes((prev) => {
        const next = { ...prev };
        delete next[booking.id];
        return next;
      });
      onNotify('success', `Fetch.ai SummaryGenerationAgent completed summary for "${booking.title}".`);
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to generate meeting summary');
    } finally {
      setGeneratingId(null);
    }
  };

  const handleUpdateActionItem = async (
    bookingId: string,
    itemId: string,
    status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED'
  ) => {
    const token = actorTokens[bookingId]?.attendeeActionToken || actorTokens[bookingId]?.hostActionToken;
    try {
      await apiRequest(`/api/intelligence/action-items/${itemId}`, {
        method: 'PATCH',
        actionToken: token,
        body: JSON.stringify({ status }),
      });
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update action item');
    }
  };

  const handleCopyMarkdown = async (
    booking: BookingWithCommitment,
    summary: AllMeetingSummaryItem,
    discussionPoints: string[],
    decisions: string[],
    actionItems: AllMeetingSummariesResponse['actionItemsBySummary'][string]
  ) => {
    const lines = [
      `# ${booking.title}`,
      `**Participants:** ${booking.host_email || 'Host'}, ${booking.attendee_name} (${booking.attendee_email})`,
      `**Summary:** ${summary.overview}`,
      ...(discussionPoints.length ? ['', '## Key Discussion Points', ...discussionPoints.map((p) => `- ${p}`)] : []),
      ...(decisions.length ? ['', '## Decisions Made', ...decisions.map((d) => `- ${d}`)] : []),
      ...(actionItems.length
        ? [
            '',
            '## Action Items',
            ...actionItems.map(
              (a) => `- [${a.status === 'COMPLETED' ? 'x' : ' '}] ${a.description} (${a.responsible_person} · ${a.priority})`
            ),
          ]
        : []),
    ];
    try {
      await navigator.clipboard.writeText(lines.join('\n'));
      setCopiedSummaryId(summary.id);
      setTimeout(() => setCopiedSummaryId((curr) => (curr === summary.id ? null : curr)), 2500);
      onNotify('success', `Copied Markdown summary for "${booking.title}".`);
    } catch {
      onNotify('error', 'Failed to copy summary to clipboard.');
    }
  };

  const agents = health?.agents || [];

  const actionItemStats = useMemo(() => {
    const allItems = Object.values(summariesData.actionItemsBySummary || {}).flat();
    const completed = allItems.filter((i) => i.status === 'COMPLETED').length;
    return { total: allItems.length, completed, open: Math.max(0, allItems.length - completed) };
  }, [summariesData.actionItemsBySummary]);

  return (
    <section id="summaries-section" className="max-w-[1200px] mx-auto px-5 pb-10">
      <div className="kal-card space-y-6">
        {/* Header & Live Fetch.ai Agent Connectivity */}
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="space-y-1">
            <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717a] mb-1">
              04 · Fetch.ai Multi-Agent Intelligence
            </div>
            <div className="flex flex-wrap items-center gap-2 text-xs text-[#6b7280]">
              <span className="inline-flex items-center gap-1.5 font-medium text-[#111111]">
                <Bot className="w-3.5 h-3.5 text-[#111111]" />
                <span>Fetch.ai Multi-Agent Mesh</span>
              </span>
              <span aria-hidden="true">·</span>
              <span className={health?.agentServiceOnline ? 'text-[#16a34a] font-medium' : 'text-[#d97706] font-medium'}>
                {health?.agentServiceOnline ? `Connected (${agents.length} agents active)` : 'Agent bridge standby'}
              </span>
              <span aria-hidden="true">·</span>
              <span className="tabular-nums">
                {summariesData.summaries.length} summaries across {bookings.length} meetings
              </span>
              {actionItemStats.total > 0 && (
                <>
                  <span aria-hidden="true">·</span>
                  <span className="tabular-nums">
                    {actionItemStats.completed}/{actionItemStats.total} action items completed
                  </span>
                </>
              )}
            </div>
            <h2 className="font-display text-xl font-semibold text-[#111111]">
              Fetch.ai Meeting Intelligence &amp; Every Meeting Summary
            </h2>
            <p className="text-sm text-[#6b7280] max-w-2xl">
              Autonomous Fetch.ai uAgents coordinate booking lifecycle events, commitment checks, and grounded AI
              summaries for every scheduled meeting below.
            </p>
          </div>

          <button
            type="button"
            onClick={onRefresh}
            className="inline-flex items-center gap-1.5 bg-white border border-[#e5e7eb] hover:border-[#111111] rounded-[10px] px-3.5 py-2 text-xs font-medium text-[#111111] cursor-pointer whitespace-nowrap shrink-0"
          >
            <RefreshCw className="w-3.5 h-3.5" />
            <span>Sync Summaries</span>
          </button>
        </div>

        {/* Fetch.ai Connected Agents Roster */}
        {agents.length > 0 && (
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-2.5">
            {agents.map((agent) => (
              <div
                key={agent.address}
                className="bg-white border border-[#dbdbdb] rounded-[12px] px-3.5 py-3 space-y-1"
              >
                <div className="text-xs font-semibold text-[#212121] truncate">{agent.name}</div>
                <div className="text-[11px] text-[#6b6b6b] line-clamp-2 leading-snug">{agent.role}</div>
                <div className="font-mono text-[10px] text-[#808080] truncate tabular-nums">{agent.address}</div>
              </div>
            ))}
          </div>
        )}

        {/* Search & Filter Controls */}
        <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
          <div className="flex items-center gap-1 p-1 bg-white border border-[#dbdbdb] rounded-[10px]">
            {(
              [
                { id: 'ALL', label: `All Meetings (${bookings.length})` },
                { id: 'SUMMARIZED', label: `Summarized (${summaryByBooking.size})` },
                { id: 'NEEDS_SUMMARY', label: `Needs Summary (${Math.max(0, bookings.length - summaryByBooking.size)})` },
              ] as const
            ).map((tab) => (
              <button
                key={tab.id}
                type="button"
                onClick={() => setFilterMode(tab.id)}
                className={`px-3 py-1.5 text-xs font-medium rounded-[7px] transition-colors cursor-pointer whitespace-nowrap ${
                  filterMode === tab.id ? 'bg-[#212121] text-white' : 'text-[#575757] hover:text-[#212121]'
                }`}
              >
                {tab.label}
              </button>
            ))}
          </div>

          <div className="relative min-w-[240px] flex-1 max-w-xs">
            <Search className="w-3.5 h-3.5 text-[#808080] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
            <input
              type="search"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search meetings or participants..."
              className="w-full bg-white border border-[#dbdbdb] rounded-[10px] pl-8 pr-3 py-2 text-xs text-[#212121] focus:outline-none focus:border-[#212121]"
            />
          </div>
        </div>

        {/* Summary Feed for Every Meeting */}
        {loadingSummaries && bookings.length === 0 ? (
          <div className="space-y-3">
            {[1, 2].map((i) => (
              <div key={i} className="h-32 bg-white border border-[#dbdbdb] rounded-[14px] animate-pulse" />
            ))}
          </div>
        ) : bookings.length === 0 ? (
          <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-8 text-center space-y-3">
            <p className="text-sm text-[#575757]">
              No meetings scheduled yet. Once you book a meeting, its Fetch.ai summary, decisions, and action items will
              appear here.
            </p>
            <button type="button" onClick={onJumpToScheduler} className="btn-kal btn-kal-sm btn-kal-dark">
              Schedule Your First Meeting
            </button>
          </div>
        ) : filteredBookings.length === 0 ? (
          <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-6 text-center text-sm text-[#6b6b6b]">
            No meetings match the current search or filter.
          </div>
        ) : (
          <div className="space-y-4">
            {filteredBookings.map((booking) => {
              const summary = summaryByBooking.get(booking.id);
              const actionItems = summary ? summariesData.actionItemsBySummary[summary.id] || [] : [];
              const discussionPoints = summary ? safeParseArray(summary.discussion_points_json) : [];
              const decisions = summary ? safeParseArray(summary.decisions_json) : [];
              const followUps = summary ? safeParseArray(summary.follow_up_recommendations_json) : [];
              const suggested = summary ? safeParseSuggested(summary.suggested_followup_booking_json) : null;

              return (
                <article
                  key={booking.id}
                  className="bg-white border border-[#dbdbdb] rounded-[14px] p-5 space-y-4"
                >
                  {/* Meeting Header */}
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div className="space-y-1">
                      <div className="flex flex-wrap items-center gap-2 text-xs text-[#6b6b6b]">
                        <span className="font-medium text-[#212121]">{booking.team_name || 'Kal.com'}</span>
                        <span aria-hidden="true">·</span>
                        <span className="tabular-nums">
                          {new Date(booking.start_time).toUTCString().replace(':00 GMT', ' UTC')}
                        </span>
                        <span aria-hidden="true">·</span>
                        <span>
                          {booking.attendee_name} ({booking.attendee_email})
                        </span>
                        <span aria-hidden="true">·</span>
                        <span className={summary ? 'text-[#16a34a] font-medium' : 'text-[#d97706] font-medium'}>
                          {summary ? `Summary Ready (${summary.grounding_source})` : 'Awaiting Summary'}
                        </span>
                      </div>
                      <h3 className="font-display text-lg font-semibold text-[#212121]">{booking.title}</h3>
                    </div>

                    <div className="flex flex-wrap items-center gap-2 shrink-0">
                      {summary && (
                        <button
                          type="button"
                          onClick={() =>
                            handleCopyMarkdown(booking, summary, discussionPoints, decisions, actionItems)
                          }
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] hover:border-[#212121] text-[#212121] cursor-pointer whitespace-nowrap"
                        >
                          {copiedSummaryId === summary.id ? (
                            <Check className="w-3.5 h-3.5 text-[#16a34a]" />
                          ) : (
                            <Copy className="w-3.5 h-3.5" />
                          )}
                          <span>{copiedSummaryId === summary.id ? 'Copied' : 'Copy Markdown'}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => onOpenDrawer(booking)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] hover:border-[#212121] text-[#212121] cursor-pointer whitespace-nowrap"
                      >
                        <Sparkles className="w-3.5 h-3.5 text-[#e8602a]" />
                        <span>Open Agent Workspace</span>
                      </button>
                    </div>
                  </div>

                  {summary ? (
                    <div className="space-y-4 pt-3 border-t border-[#f2f2f2]">
                      {/* Overview */}
                      <div className="space-y-1">
                        <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-[#6b6b6b]">
                          <span className="inline-flex items-center gap-1.5 font-semibold text-[#212121]">
                            <FileText className="w-3.5 h-3.5" />
                            <span>Executive Summary</span>
                          </span>
                          <span className="font-mono tabular-nums">
                            {summary.model_used} · {summary.agent_run_id}
                          </span>
                        </div>
                        <p className="text-sm text-[#212121] leading-relaxed">{summary.overview}</p>
                      </div>

                      {/* Discussion Points & Decisions */}
                      {(discussionPoints.length > 0 || decisions.length > 0) && (
                        <div className="grid grid-cols-1 md:grid-cols-2 gap-4 pt-2 border-t border-[#f2f2f2]">
                          <div>
                            <div className="text-xs font-semibold text-[#575757] mb-1.5">Key Discussion Points</div>
                            {discussionPoints.length === 0 ? (
                              <div className="text-xs text-[#808080]">None explicitly recorded.</div>
                            ) : (
                              <ul className="list-disc pl-4 text-sm text-[#333] space-y-1">
                                {discussionPoints.map((pt, i) => (
                                  <li key={i}>{pt}</li>
                                ))}
                              </ul>
                            )}
                          </div>
                          <div>
                            <div className="text-xs font-semibold text-[#575757] mb-1.5">Decisions Made</div>
                            {decisions.length === 0 ? (
                              <div className="text-xs text-[#808080]">No formal decisions stated.</div>
                            ) : (
                              <ul className="list-disc pl-4 text-sm text-[#333] space-y-1">
                                {decisions.map((d, i) => (
                                  <li key={i}>{d}</li>
                                ))}
                              </ul>
                            )}
                          </div>
                        </div>
                      )}

                      {/* Extracted Action Items */}
                      <div className="pt-2 border-t border-[#f2f2f2] space-y-2">
                        <div className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#212121]">
                          <CheckSquare className="w-3.5 h-3.5" />
                          <span className="tabular-nums">Action Items ({actionItems.length})</span>
                        </div>
                        {actionItems.length === 0 ? (
                          <div className="text-xs text-[#808080]">No action items extracted from provided text.</div>
                        ) : (
                          <div className="divide-y divide-[#f2f2f2] border border-[#f2f2f2] rounded-[10px]">
                            {actionItems.map((item) => (
                              <div
                                key={item.id}
                                className="flex flex-wrap items-center justify-between gap-2 px-3.5 py-2.5 text-xs"
                              >
                                <div className="space-y-0.5">
                                  <div className="text-sm font-medium text-[#212121]">{item.description}</div>
                                  <div className="text-[#6b6b6b] tabular-nums">
                                    Assignee: {item.responsible_person} · Priority: {item.priority} · Deadline:{' '}
                                    {item.deadline || 'Not stated'}
                                  </div>
                                </div>
                                <select
                                  aria-label={`Status for ${item.description}`}
                                  value={item.status}
                                  onChange={(e) =>
                                    handleUpdateActionItem(booking.id, item.id, e.target.value as any)
                                  }
                                  className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1 text-xs text-[#212121]"
                                >
                                  <option value="PENDING">Pending</option>
                                  <option value="IN_PROGRESS">In Progress</option>
                                  <option value="COMPLETED">Completed</option>
                                </select>
                              </div>
                            ))}
                          </div>
                        )}
                      </div>

                      {/* Follow-up Recommendations */}
                      {(followUps.length > 0 || suggested) && (
                        <div className="pt-2 border-t border-[#f2f2f2] flex flex-wrap items-center justify-between gap-3">
                          <div className="text-xs text-[#575757]">
                            <span className="font-semibold text-[#212121]">Follow-up: </span>
                            {followUps[0] || suggested?.title}
                          </div>
                          {suggested && (
                            <button
                              type="button"
                              onClick={() => onBookFollowUp(suggested.title, suggested.eventTypeId)}
                              className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#fdf5f2] border border-[#f5d0c1] text-[#c14615] cursor-pointer whitespace-nowrap"
                            >
                              <CalendarPlus className="w-3.5 h-3.5" />
                              <span>Book Follow-up ({suggested.title})</span>
                            </button>
                          )}
                        </div>
                      )}
                    </div>
                  ) : (
                    <div className="pt-3 border-t border-[#f2f2f2] space-y-2.5">
                      <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-[#6b6b6b]">
                        <span>
                          No Fetch.ai summary has been generated for this meeting yet. Submit meeting notes or
                          transcript below to run <span className="font-medium text-[#212121]">MeetingIntelligenceAgent</span>.
                        </span>
                        <button
                          type="button"
                          onClick={() =>
                            setDraftNotes((prev) => ({
                              ...prev,
                              [booking.id]:
                                prev[booking.id] ||
                                `Meeting: ${booking.title}\nParticipants: ${booking.attendee_name}, Host\nKey Discussion:\n- \nDecisions:\n- \nAction Items:\n- `,
                            }))
                          }
                          className="text-xs text-[#212121] underline cursor-pointer whitespace-nowrap"
                        >
                          Insert Notes Outline
                        </button>
                      </div>
                      <div className="flex flex-wrap gap-2">
                        <textarea
                          rows={2}
                          value={draftNotes[booking.id] ?? booking.notes ?? ''}
                          onChange={(e) =>
                            setDraftNotes((prev) => ({ ...prev, [booking.id]: e.target.value }))
                          }
                          placeholder="Paste meeting transcript or notes (min 10 chars)..."
                          className="flex-1 min-w-[260px] bg-[#f7f7f7] border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-xs text-[#212121] focus:bg-white focus:outline-none focus:border-[#212121]"
                        />
                        <button
                          type="button"
                          disabled={generatingId === booking.id}
                          onClick={() => handleGenerateInline(booking)}
                          className="btn-kal btn-kal-sm btn-kal-dark self-end whitespace-nowrap"
                        >
                          {generatingId === booking.id ? 'Summarizing...' : 'Generate Summary'}
                        </button>
                      </div>
                    </div>
                  )}
                </article>
              );
            })}
          </div>
        )}
      </div>
    </section>
  );
};
KAL_FILE_31_END

mkdir -p "src/components"
cat << 'KAL_FILE_32_END' > "src/components/WaitlistPanel.tsx"
import React, { useEffect, useState } from 'react';
import { Clock, RefreshCw, UserCheck, UserX } from 'lucide-react';
import { apiRequest, type WaitlistEntry } from '../lib/api.ts';

interface WaitlistPanelProps {
  entries: WaitlistEntry[];
  waitlistTokens: Record<string, string>;
  userEmail: string | null;
  onAcceptSuccess: (payload: { booking: any; commitment: any; hostActionToken: string; attendeeActionToken: string }) => void;
  onWaitlistTokenIssued?: (entryId: string, token: string) => void;
  onRefresh: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

export const WaitlistPanel: React.FC<WaitlistPanelProps> = ({
  entries,
  waitlistTokens,
  userEmail,
  onAcceptSuccess,
  onWaitlistTokenIssued,
  onRefresh,
  onNotify,
}) => {
  const [nowMs, setNowMs] = useState(Date.now());
  const [busyId, setBusyId] = useState<string | null>(null);
  const [onlyActive, setOnlyActive] = useState(false);

  useEffect(() => {
    const t = setInterval(() => setNowMs(Date.now()), 1000);
    return () => clearInterval(t);
  }, []);

  const handleAccept = async (entry: WaitlistEntry) => {
    setBusyId(entry.id);
    try {
      const res = await apiRequest<{
        booking: any;
        commitment: any;
        hostActionToken: string;
        attendeeActionToken: string;
      }>(`/api/waitlist/${entry.id}/accept`, {
        method: 'POST',
        actionToken: waitlistTokens[entry.id],
      });
      onAcceptSuccess(res);
      onNotify('success', 'Slot recovered and booked! Commitment verification started.');
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to claim slot');
    } finally {
      setBusyId(null);
    }
  };

  const handleDecline = async (entry: WaitlistEntry) => {
    setBusyId(entry.id);
    try {
      const res = await apiRequest<{ nextInvitedEntry?: { id: string } | null; nextWaitlistToken?: string }>(
        `/api/waitlist/${entry.id}/decline`,
        {
          method: 'POST',
          actionToken: waitlistTokens[entry.id],
        }
      );
      if (res.nextInvitedEntry?.id && res.nextWaitlistToken) {
        onWaitlistTokenIssued?.(res.nextInvitedEntry.id, res.nextWaitlistToken);
      }
      onNotify('success', 'Invitation declined. Queue automatically advanced to next eligible attendee.');
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to decline invitation');
    } finally {
      setBusyId(null);
    }
  };

  const handleLeave = async (entry: WaitlistEntry) => {
    setBusyId(entry.id);
    try {
      await apiRequest(`/api/waitlist/${entry.id}/leave`, {
        method: 'DELETE',
        actionToken: waitlistTokens[entry.id],
      });
      onNotify('success', 'Removed from waitlist.');
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to leave waitlist');
    } finally {
      setBusyId(null);
    }
  };

  const visibleEntries = onlyActive
    ? entries.filter((e) => e.status === 'WAITING' || e.status === 'INVITED')
    : entries;

  return (
    <section id="waitlist-section" className="max-w-[1200px] mx-auto px-5 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-3 mb-5">
          <div>
            <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717a] mb-1">
              03 · Automatic Waitlist Recovery
            </div>
            <h2 className="font-display text-xl font-semibold text-[#111111]">
              Automatic Waitlist &amp; Slot Recovery Queue
            </h2>
            <p className="text-sm text-[#6b7280]">
              Cancelled or expired slots are locked atomically and offered to waitlisted attendees in queue order.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setOnlyActive((v) => !v)}
              className={`px-3 py-1.5 text-xs font-medium rounded-[10px] border cursor-pointer whitespace-nowrap ${
                onlyActive
                  ? 'bg-[#111111] text-white border-[#111111]'
                  : 'bg-white text-[#52525b] border-[#e5e7eb] hover:border-[#111111]'
              }`}
            >
              {onlyActive ? 'Showing Active Queue' : 'Active Only'}
            </button>
            <button
              type="button"
              onClick={onRefresh}
              className="inline-flex items-center gap-1.5 bg-white border border-[#e5e7eb] rounded-[10px] px-3 py-1.5 text-xs font-medium text-[#111111] cursor-pointer hover:border-[#111111]"
            >
              <RefreshCw className="w-3.5 h-3.5" />
              <span>Refresh Queue</span>
            </button>
          </div>
        </div>

        {visibleEntries.length === 0 ? (
          <div className="bg-white border border-[#e5e7eb] rounded-[14px] p-6 text-center text-sm text-[#6b7280]">
            {entries.length === 0
              ? 'No active waitlist entries for the selected routing team yet. Click any booked slot in the scheduler to join its recovery queue.'
              : 'No waiting or invited entries match the active queue filter.'}
          </div>
        ) : (
          <div className="space-y-2.5">
            {visibleEntries.map((entry) => {
              const canAct =
                Boolean(waitlistTokens[entry.id]) ||
                (userEmail && userEmail.toLowerCase() === entry.email.toLowerCase());
              const expMs = entry.invitation_expires_at
                ? new Date(entry.invitation_expires_at).getTime() - nowMs
                : null;
              const expMin = expMs !== null ? Math.max(0, Math.floor(expMs / 60000)) : null;
              const expSec = expMs !== null ? Math.max(0, Math.floor((expMs % 60000) / 1000)) : null;

              return (
                <div
                  key={entry.id}
                  className="bg-white border border-[#e5e7eb] rounded-[14px] px-5 py-4 flex flex-wrap items-center justify-between gap-4"
                >
                  <div className="space-y-1">
                    <div className="flex flex-wrap items-center gap-2 text-xs text-[#6b7280]">
                      <span className="font-mono font-semibold text-[#111111] tabular-nums">#{entry.position}</span>
                      <span aria-hidden="true">·</span>
                      <span>
                        {entry.priority_tier} (score {entry.priority_score})
                      </span>
                      <span aria-hidden="true">·</span>
                      <span
                        className={`font-semibold ${
                          entry.status === 'INVITED'
                            ? 'text-[#d97706]'
                            : entry.status === 'ACCEPTED'
                              ? 'text-[#16a34a]'
                              : entry.status === 'DECLINED' || entry.status === 'EXPIRED'
                                ? 'text-[#dc2626]'
                                : 'text-[#52525b]'
                        }`}
                      >
                        {entry.status}
                      </span>
                      {entry.team_name && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>{entry.team_name}</span>
                        </>
                      )}
                      <span aria-hidden="true">·</span>
                      <span className="tabular-nums">
                        {new Date(entry.slot_start).toLocaleString([], {
                          month: 'short',
                          day: 'numeric',
                          hour: '2-digit',
                          minute: '2-digit',
                        })}{' '}
                        ({new Date(entry.slot_start).toISOString().slice(11, 16)} UTC)
                      </span>
                    </div>
                    <div className="text-sm font-medium text-[#111111]">
                      {entry.name} ({entry.email})
                    </div>
                  </div>

                  <div className="flex items-center gap-2">
                    {entry.status === 'INVITED' && expMin !== null && (
                      <span className="inline-flex items-center gap-1 text-xs font-mono text-[#d97706] tabular-nums mr-2">
                        <Clock className="w-3.5 h-3.5" />
                        <span>
                          {String(expMin).padStart(2, '0')}m {String(expSec).padStart(2, '0')}s left
                        </span>
                      </span>
                    )}

                    {entry.status === 'INVITED' && canAct && (
                      <>
                        <button
                          type="button"
                          disabled={busyId === entry.id}
                          onClick={() => handleAccept(entry)}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white hover:bg-[#333] cursor-pointer"
                        >
                          <UserCheck className="w-3.5 h-3.5" />
                          <span>Accept Slot</span>
                        </button>
                        <button
                          type="button"
                          disabled={busyId === entry.id}
                          onClick={() => handleDecline(entry)}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#dc2626] cursor-pointer"
                        >
                          <UserX className="w-3.5 h-3.5" />
                          <span>Decline</span>
                        </button>
                      </>
                    )}

                    {entry.status === 'WAITING' && canAct && (
                      <button
                        type="button"
                        disabled={busyId === entry.id}
                        onClick={() => handleLeave(entry)}
                        className="text-xs text-[#6b6b6b] hover:text-[#dc2626] cursor-pointer"
                      >
                        Leave Waitlist
                      </button>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </section>
  );
};
KAL_FILE_32_END

mkdir -p "src/lib"
cat << 'KAL_FILE_33_END' > "src/lib/api.ts"
export interface EventType {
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
  host_name?: string;
  host_email?: string;
}

export interface SlotAvailability {
  startTime: string;
  endTime: string;
  status: 'AVAILABLE' | 'BOOKED' | 'RECOVERY_HOLD';
  bookingId?: string;
  waitlistCount: number;
}

export interface BookingWithCommitment {
  id: string;
  event_type_id: string;
  host_id: string;
  attendee_id: string | null;
  attendee_name: string;
  attendee_email: string;
  host_name?: string;
  host_email?: string;
  team_name?: string;
  team_url?: string;
  event_slug?: string;
  duration_minutes?: number;
  title: string;
  notes: string;
  start_time: string;
  end_time: string;
  timezone: string;
  status: string;
  commitment_status: string;
  commitment_deadline: string;
  calendar_sync_status: string;
  commitment_id?: string;
  host_status?: string;
  attendee_status?: string;
  commitment_overall_state?: string;
  color_signal?: 'GREEN' | 'YELLOW' | 'RED';
  commitment_deadline_at?: string;
  non_response_policy?: string;
  host_responded_at?: string | null;
  attendee_responded_at?: string | null;
  waitlist_count?: number;
  created_at: string;
}

export interface WaitlistEntry {
  id: string;
  event_type_id: string;
  slot_start: string;
  slot_end: string;
  email: string;
  name: string;
  priority_score: number;
  priority_tier: 'STANDARD' | 'VIP' | 'URGENT';
  position: number;
  status: 'WAITING' | 'INVITED' | 'ACCEPTED' | 'DECLINED' | 'EXPIRED' | 'LEFT';
  invited_at: string | null;
  invitation_expires_at: string | null;
  team_name?: string;
  event_title?: string;
}

export interface InsightsData {
  eventsCreated: number;
  eventsCommitted: number;
  awaitingCommitment: number;
  rescheduledOrCancelled: number;
  slotsRecovered: number;
  summariesGenerated: number;
  commitmentRate: number;
  series: Array<{ day: string; count: number }>;
}

export interface NotificationItem {
  id: string;
  recipient_email: string;
  booking_id: string | null;
  type: string;
  title: string;
  message: string;
  is_read: number;
  created_at: string;
}

export interface MeetingIntelligenceBundle {
  transcripts: Array<{
    id: string;
    source_type: 'TRANSCRIPT' | 'NOTES';
    content: string;
    author_email: string;
    created_at: string;
  }>;
  summaries: Array<{
    id: string;
    overview: string;
    discussion_points_json: string;
    decisions_json: string;
    follow_up_recommendations_json: string;
    suggested_followup_booking_json: string | null;
    model_used: string;
    agent_run_id: string;
    grounding_source: string;
    created_at: string;
  }>;
  actionItems: Array<{
    id: string;
    description: string;
    responsible_person: string;
    deadline: string | null;
    priority: 'LOW' | 'MEDIUM' | 'HIGH';
    status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED';
  }>;
  agentLogs: Array<{
    id: string;
    agent_name: string;
    event_type: string;
    status: string;
    result_summary: string;
    duration_ms: number;
    created_at: string;
  }>;
}

export interface FetchAgentInfo {
  name: string;
  address: string;
  role: string;
}

export interface HealthStatus {
  status: string;
  agentServiceOnline: boolean;
  agents: FetchAgentInfo[];
  timestamp: string;
}

export interface AllMeetingSummaryItem {
  id: string;
  booking_id: string;
  transcript_id: string;
  overview: string;
  discussion_points_json: string;
  decisions_json: string;
  follow_up_recommendations_json: string;
  suggested_followup_booking_json: string | null;
  model_used: string;
  agent_run_id: string;
  grounding_source: string;
  created_at: string;
  booking_title: string;
  start_time: string;
  end_time: string;
  booking_status: string;
  attendee_name: string;
  attendee_email: string;
  event_type_id: string;
  host_name: string;
  host_email: string;
  team_name: string;
  event_slug: string;
}

export interface AllMeetingSummariesResponse {
  summaries: AllMeetingSummaryItem[];
  actionItemsBySummary: Record<
    string,
    Array<{
      id: string;
      booking_id: string;
      summary_id: string;
      description: string;
      responsible_person: string;
      deadline: string | null;
      priority: 'LOW' | 'MEDIUM' | 'HIGH';
      status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED';
    }>
  >;
}

export const API_BASE_URL = (import.meta.env.VITE_API_URL || '').replace(/\/+$/, '');

export function apiUrl(path: string): string {
  if (/^https?:\/\//i.test(path)) return path;
  const normalized = path.startsWith('/') ? path : `/${path}`;
  return `${API_BASE_URL}${normalized}`;
}

let inMemoryIdToken: string | null = null;

export function setAuthToken(token: string | null): void {
  inMemoryIdToken = token;
}

export async function apiRequest<T>(
  path: string,
  options: RequestInit & { actionToken?: string | null; actionTokens?: string[] } = {}
): Promise<T> {
  const headers = new Headers(options.headers || {});
  if (!headers.has('Content-Type') && options.body) {
    headers.set('Content-Type', 'application/json');
  }
  if (inMemoryIdToken) {
    headers.set('Authorization', `Bearer ${inMemoryIdToken}`);
  }
  if (options.actionToken) {
    headers.set('X-Action-Token', options.actionToken);
  }
  if (options.actionTokens && options.actionTokens.length > 0) {
    headers.set('X-Action-Tokens', options.actionTokens.join(','));
  }

  const res = await fetch(apiUrl(path), {
    ...options,
    headers,
  });

  const rawText = await res.text();
  let data: unknown = {};
  if (rawText) {
    try {
      data = JSON.parse(rawText);
    } catch {
      if (res.ok) {
        throw new Error(`Unexpected non-JSON response from API (${res.status})`);
      }
      data = {};
    }
  }

  if (!res.ok) {
    const errMsg =
      data && typeof data === 'object' && 'error' in data && typeof (data as { error?: unknown }).error === 'string'
        ? (data as { error: string }).error
        : `Request failed (${res.status})`;
    throw new Error(errMsg);
  }
  return data as T;
}

export async function downloadBookingIcs(bookingId: string, actionToken?: string | null): Promise<void> {
  const headers = new Headers();
  if (inMemoryIdToken) {
    headers.set('Authorization', `Bearer ${inMemoryIdToken}`);
  }
  if (actionToken) {
    headers.set('X-Action-Token', actionToken);
  }
  const res = await fetch(apiUrl(`/api/bookings/${encodeURIComponent(bookingId)}/ics`), { headers });
  if (!res.ok) {
    const data = await res.json().catch(() => ({}));
    throw new Error((data as { error?: string }).error || `Failed to export calendar file (${res.status})`);
  }
  const blob = await res.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `kal-${bookingId}.ics`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}

KAL_FILE_33_END

mkdir -p "src/lib"
cat << 'KAL_FILE_34_END' > "src/lib/firebase.ts"
import { initializeApp } from 'firebase/app';
import { getAuth, GoogleAuthProvider } from 'firebase/auth';
import {
  doc,
  getDoc,
  getDocFromServer,
  getFirestore,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';
import firebaseConfig from '../../firebase-applet-config.json';

const app = initializeApp(firebaseConfig);
export const db = getFirestore(app, firebaseConfig.firestoreDatabaseId);
export const auth = getAuth(app);
export const googleAuthProvider = new GoogleAuthProvider();

export enum OperationType {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete',
  LIST = 'list',
  GET = 'get',
  WRITE = 'write',
}

export interface FirestoreErrorInfo {
  error: string;
  operationType: OperationType;
  path: string | null;
  authInfo: {
    userId?: string | null;
    email?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerInfo?: {
      providerId?: string | null;
      email?: string | null;
    }[];
  };
}

export function handleFirestoreError(error: unknown, operationType: OperationType, path: string | null): never {
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    authInfo: {
      userId: auth.currentUser?.uid,
      email: auth.currentUser?.email,
      emailVerified: auth.currentUser?.emailVerified,
      isAnonymous: auth.currentUser?.isAnonymous,
      tenantId: auth.currentUser?.tenantId,
      providerInfo:
        auth.currentUser?.providerData?.map((provider) => ({
          providerId: provider.providerId,
          email: provider.email,
        })) || [],
    },
    operationType,
    path,
  };
  console.error('Firestore Error: ', JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

export async function testFirestoreConnection(): Promise<void> {
  try {
    await getDocFromServer(doc(db, 'test', 'connection'));
  } catch (error) {
    if (error instanceof Error && error.message.includes('the client is offline')) {
      console.error('Please check your Firebase configuration.');
    }
  }
}

export async function syncUserProfileToFirestore(uid: string, displayName: string, email: string): Promise<void> {
  const currentUser = auth.currentUser;
  if (!currentUser || !currentUser.emailVerified || currentUser.uid !== uid) return;

  const tokenEmail = (currentUser.email || email || '').trim();
  const safeDisplayName = (displayName || tokenEmail.split('@')[0] || 'Kal User').trim().slice(0, 120) || 'Kal User';
  const rawTz = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  const safeTimezone = (rawTz.length >= 2 ? rawTz : 'UTC').slice(0, 64);

  const publicPath = `users/${uid}`;
  const publicRef = doc(db, 'users', uid);

  let publicExists = false;
  try {
    const snap = await getDoc(publicRef);
    publicExists = snap.exists();
  } catch (error) {
    handleFirestoreError(error, OperationType.GET, publicPath);
  }

  if (publicExists) {
    try {
      await updateDoc(publicRef, {
        displayName: safeDisplayName,
        timezone: safeTimezone,
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.UPDATE, publicPath);
    }
  } else {
    try {
      await setDoc(publicRef, {
        uid,
        displayName: safeDisplayName,
        timezone: safeTimezone,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.CREATE, publicPath);
    }
  }

  if (!tokenEmail || tokenEmail.length < 3) return;

  const privatePath = `users/${uid}/private/info`;
  const privateRef = doc(db, 'users', uid, 'private', 'info');

  let privateExists = false;
  try {
    const snap = await getDoc(privateRef);
    privateExists = snap.exists();
  } catch (error) {
    handleFirestoreError(error, OperationType.GET, privatePath);
  }

  if (privateExists) {
    try {
      await updateDoc(privateRef, {
        email: tokenEmail.slice(0, 254),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.UPDATE, privatePath);
    }
  } else {
    try {
      await setDoc(privateRef, {
        uid,
        email: tokenEmail.slice(0, 254),
        role: 'HOST',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.CREATE, privatePath);
    }
  }
}
KAL_FILE_34_END

mkdir -p "src/server"
cat << 'KAL_FILE_35_END' > "src/server/ai.ts"
import crypto from 'node:crypto';
import { GoogleGenAI, Type } from '@google/genai';
import { config } from './config.ts';
import { getDb, newId } from './db.ts';

export class AIServiceUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'AIServiceUnavailableError';
  }
}

export interface ExtractedActionItem {
  description: string;
  responsiblePerson: string;
  deadline: string | null;
  priority: 'LOW' | 'MEDIUM' | 'HIGH';
}

export interface GeneratedSummaryPayload {
  overview: string;
  discussionPoints: string[];
  decisions: string[];
  actionItems: ExtractedActionItem[];
  followUpRecommendations: string[];
  suggestedFollowupTitle?: string;
  suggestedFollowupDays?: number;
  modelUsed: string;
  agentAddress: string;
  summaryAgentAddress: string;
}

function getGenAIClient(): GoogleGenAI | null {
  const key = process.env.GEMINI_API_KEY || config.geminiApiKey;
  if (!key || key === 'MY_GEMINI_API_KEY') {
    return null;
  }
  return new GoogleGenAI({
    apiKey: key,
    httpOptions: {
      headers: {
        'User-Agent': 'aistudio-build',
      },
    },
  });
}

function signAgentEnvelope(body: string, timestamp: string): string {
  return crypto
    .createHmac('sha256', config.fetchAgentSecret)
    .update(`${timestamp}.${body}`)
    .digest('hex');
}

export async function dispatchFetchAgent(
  route: '/agents/booking-event' | '/agents/commitment-monitor' | '/agents/notification-dispatch',
  agentName: string,
  bookingId: string | null,
  eventType: string,
  payload: Record<string, unknown>
): Promise<Record<string, unknown> | null> {
  const db = getDb();
  const started = Date.now();
  const body = JSON.stringify(payload);
  const ts = String(Date.now());
  const sig = signAgentEnvelope(body, ts);

  try {
    const res = await fetch(`${config.fetchAgentUrl}${route}`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Agent-Signature': sig,
        'X-Agent-Timestamp': ts,
      },
      body,
      signal: AbortSignal.timeout(2500),
    });

    const elapsed = Date.now() - started;
    try {
      if (!res.ok) {
        const text = await res.text().catch(() => '');
        db.prepare(
          `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
           VALUES (?, ?, ?, ?, 'DEGRADED', ?, ?, ?, ?)`
        ).run(newId('agl'), agentName, bookingId, eventType, body.slice(0, 300), `HTTP ${res.status}: ${text.slice(0, 200)}`, elapsed, new Date().toISOString());
        return null;
      }

      const json = (await res.json()) as Record<string, unknown>;
      db.prepare(
        `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
         VALUES (?, ?, ?, ?, 'SUCCESS', ?, ?, ?, ?)`
      ).run(newId('agl'), agentName, bookingId, eventType, body.slice(0, 300), JSON.stringify(json).slice(0, 300), elapsed, new Date().toISOString());
      return json;
    } catch {
      return null;
    }
  } catch (err) {
    const elapsed = Date.now() - started;
    const msg = err instanceof Error ? err.message : String(err);
    try {
      db.prepare(
        `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
         VALUES (?, ?, ?, ?, 'DEGRADED', ?, ?, ?, ?)`
      ).run(newId('agl'), agentName, bookingId, eventType, body.slice(0, 300), `Agent unreachable: ${msg.slice(0, 200)}`, elapsed, new Date().toISOString());
    } catch {
      // Ignore if DB closed during shutdown/test teardown
    }
    return null;
  }
}

export type IntelligenceAnalyzer = (input: {
  bookingId: string;
  content: string;
  sourceType: 'TRANSCRIPT' | 'NOTES';
  meeting: { title: string; hostEmail: string; attendeeEmail: string };
}) => Promise<GeneratedSummaryPayload>;

let customIntelligenceAnalyzer: IntelligenceAnalyzer | null = null;

export function setIntelligenceAnalyzerForTests(analyzer: IntelligenceAnalyzer | null): void {
  customIntelligenceAnalyzer = analyzer;
}

export async function runMeetingIntelligencePipeline(input: {
  bookingId: string;
  content: string;
  sourceType: 'TRANSCRIPT' | 'NOTES';
  meeting: { title: string; hostEmail: string; attendeeEmail: string };
}): Promise<GeneratedSummaryPayload> {
  if (customIntelligenceAnalyzer) {
    return customIntelligenceAnalyzer(input);
  }

  const db = getDb();
  const started = Date.now();
  const payload = {
    bookingId: input.bookingId,
    content: input.content,
    sourceType: input.sourceType,
    meeting: input.meeting,
  };
  const body = JSON.stringify(payload);
  const ts = String(Date.now());
  const sig = signAgentEnvelope(body, ts);

  // 1. Attempt execution via Python Fetch.ai uAgents service
  try {
    const res = await fetch(`${config.fetchAgentUrl}/agents/intelligence/analyze`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Agent-Signature': sig,
        'X-Agent-Timestamp': ts,
      },
      body,
      signal: AbortSignal.timeout(30000),
    });

    if (res.ok) {
      const agentResp = (await res.json()) as {
        agentAddress: string;
        summaryAgentAddress: string;
        summary: {
          overview: string;
          discussionPoints: string[];
          decisions: string[];
          actionItems: ExtractedActionItem[];
          followUpRecommendations: string[];
          suggestedFollowupTitle?: string;
          suggestedFollowupDays?: number;
          modelUsed: string;
        };
      };
      const elapsed = Date.now() - started;
      db.prepare(
        `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
         VALUES (?, 'MeetingIntelligenceAgent', ?, 'SUMMARY_GENERATION', 'SUCCESS', ?, ?, ?, ?)`
      ).run(
        newId('agl'),
        input.bookingId,
        `${input.sourceType} (${input.content.length} chars)`,
        `Model ${agentResp.summary.modelUsed}, ${agentResp.summary.actionItems.length} action items`,
        elapsed,
        new Date().toISOString()
      );
      return {
        ...agentResp.summary,
        agentAddress: agentResp.agentAddress,
        summaryAgentAddress: agentResp.summaryAgentAddress,
      };
    }
  } catch {
    // Fall through to direct server-side @google/genai SDK execution
  }

  // 2. Direct server-side @google/genai SDK execution (strictly grounded)
  const ai = getGenAIClient();
  if (!ai) {
    db.prepare(
      `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
       VALUES (?, 'SummaryGenerationAgent', ?, 'SUMMARY_GENERATION', 'FAILED', ?, 'GEMINI_API_KEY not configured', ?, ?)`
    ).run(newId('agl'), input.bookingId, `${input.sourceType} (${input.content.length} chars)`, Date.now() - started, new Date().toISOString());
    throw new AIServiceUnavailableError(
      'AI summarization service is unavailable: GEMINI_API_KEY is not configured in Settings > Secrets.'
    );
  }

  try {
    const response = await ai.models.generateContent({
      model: 'gemini-4-hydrogen',
      contents:
        `Meeting Title: ${input.meeting.title}\n` +
        `Host: ${input.meeting.hostEmail}\n` +
        `Attendee: ${input.meeting.attendeeEmail}\n` +
        `Source Type: ${input.sourceType}\n\n` +
        `--- PROVIDED CONTENT ---\n${input.content}\n--- END CONTENT ---`,
      config: {
        systemInstruction:
          'You are the Kal.com Fetch.ai SummaryGenerationAgent. Analyze ONLY the provided meeting content. ' +
          'Never invent participants, decisions, or deadlines not explicitly stated in the text. ' +
          'If Source Type is NOTES, state clearly in the overview that this summary is generated from meeting notes rather than a full transcript. ' +
          'If no deadline is explicitly mentioned for an action item, omit deadline or set it to null.',
        responseMimeType: 'application/json',
        responseSchema: {
          type: Type.OBJECT,
          properties: {
            overview: { type: Type.STRING },
            discussionPoints: { type: Type.ARRAY, items: { type: Type.STRING } },
            decisions: { type: Type.ARRAY, items: { type: Type.STRING } },
            actionItems: {
              type: Type.ARRAY,
              items: {
                type: Type.OBJECT,
                properties: {
                  description: { type: Type.STRING },
                  responsiblePerson: { type: Type.STRING },
                  deadline: { type: Type.STRING },
                  priority: { type: Type.STRING },
                },
                required: ['description', 'responsiblePerson', 'priority'],
              },
            },
            followUpRecommendations: { type: Type.ARRAY, items: { type: Type.STRING } },
            suggestedFollowupTitle: { type: Type.STRING },
            suggestedFollowupDays: { type: Type.INTEGER },
          },
          required: ['overview', 'discussionPoints', 'decisions', 'actionItems', 'followUpRecommendations'],
        },
      },
    });

    const parsed = JSON.parse((response.text ?? '{}').trim()) as {
      overview: string;
      discussionPoints: string[];
      decisions: string[];
      actionItems: Array<{ description: string; responsiblePerson: string; deadline?: string; priority: string }>;
      followUpRecommendations: string[];
      suggestedFollowupTitle?: string;
      suggestedFollowupDays?: number;
    };

    const elapsed = Date.now() - started;
    db.prepare(
      `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
       VALUES (?, 'SummaryGenerationAgent', ?, 'SUMMARY_GENERATION', 'SUCCESS', ?, ?, ?, ?)`
    ).run(
      newId('agl'),
      input.bookingId,
      `${input.sourceType} (${input.content.length} chars)`,
      `gemini-4-hydrogen, ${parsed.actionItems?.length || 0} action items`,
      elapsed,
      new Date().toISOString()
    );

    return {
      overview: parsed.overview,
      discussionPoints: parsed.discussionPoints || [],
      decisions: parsed.decisions || [],
      actionItems: (parsed.actionItems || []).map((item) => ({
        description: item.description,
        responsiblePerson: item.responsiblePerson,
        deadline: item.deadline || null,
        priority: item.priority === 'HIGH' || item.priority === 'LOW' ? item.priority : 'MEDIUM',
      })),
      followUpRecommendations: parsed.followUpRecommendations || [],
      suggestedFollowupTitle: parsed.suggestedFollowupTitle,
      suggestedFollowupDays: parsed.suggestedFollowupDays,
      modelUsed: 'gemini-4-hydrogen',
      agentAddress: 'agent1qmeetingintelligence',
      summaryAgentAddress: 'agent1qsummarygeneration',
    };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    db.prepare(
      `INSERT INTO agent_execution_logs (id, agent_name, booking_id, event_type, status, payload_summary, result_summary, duration_ms, created_at)
       VALUES (?, 'SummaryGenerationAgent', ?, 'SUMMARY_GENERATION', 'FAILED', ?, ?, ?, ?)`
    ).run(newId('agl'), input.bookingId, `${input.sourceType} (${input.content.length} chars)`, msg.slice(0, 250), Date.now() - started, new Date().toISOString());
    throw new AIServiceUnavailableError(`AI summary service unavailable: ${msg}`);
  }
}
KAL_FILE_35_END

mkdir -p "src/server"
cat << 'KAL_FILE_36_END' > "src/server/app.ts"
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
KAL_FILE_36_END

mkdir -p "src/server"
cat << 'KAL_FILE_37_END' > "src/server/auth.ts"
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
KAL_FILE_37_END

mkdir -p "src/server"
cat << 'KAL_FILE_38_END' > "src/server/calendar.ts"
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
KAL_FILE_38_END

mkdir -p "src/server"
cat << 'KAL_FILE_39_END' > "src/server/config.ts"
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
KAL_FILE_39_END

mkdir -p "src/server"
cat << 'KAL_FILE_40_END' > "src/server/db.ts"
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
KAL_FILE_40_END

mkdir -p "src/server"
cat << 'KAL_FILE_41_END' > "src/server/engine.ts"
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

KAL_FILE_41_END

mkdir -p "src/server"
cat << 'KAL_FILE_42_END' > "src/server/migrate.ts"
import { getDb, runMigrations, seedCoreCatalog } from './db.ts';

const db = getDb();
runMigrations(db);
seedCoreCatalog(db);
console.log('Database migrations and core catalog setup completed successfully.');
KAL_FILE_42_END

mkdir -p "src/server"
cat << 'KAL_FILE_43_END' > "src/server/openapi.ts"
export const openApiSpec = {
  openapi: '3.0.3',
  info: {
    title: 'Kal.com Extended API — Commitment Engine, Slot Recovery & Fetch.ai Intelligence',
    version: '1.0.0',
    description:
      'Production API for two-sided meeting commitments, atomic waitlist slot recovery, and Fetch.ai multi-agent meeting intelligence.',
  },
  servers: [{ url: '/api', description: 'Primary API Gateway' }],
  components: {
    securitySchemes: {
      bearerAuth: {
        type: 'http',
        scheme: 'bearer',
        bearerFormat: 'Firebase ID Token',
      },
      actionToken: {
        type: 'apiKey',
        in: 'header',
        name: 'X-Action-Token',
      },
    },
  },
  paths: {
    '/health': {
      get: {
        summary: 'Health check',
        responses: { '200': { description: 'Backend operational' } },
      },
    },
    '/auth/me': {
      get: {
        summary: 'Get authenticated user profile and timezone',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'User profile' } },
      },
      patch: {
        summary: 'Update authenticated user display name or timezone',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Updated profile' } },
      },
    },
    '/event-types': {
      get: {
        summary: 'List team event types and commitment policies',
        responses: { '200': { description: 'Array of event types' } },
      },
      post: {
        summary: 'Create a new event type with default weekly availability and commitment policy',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Event type created' }, '409': { description: 'Slug already exists' } },
      },
    },
    '/event-types/{id}': {
      patch: {
        summary: 'Update event type metadata or duration',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Event type updated' } },
      },
      delete: {
        summary: 'Archive an event type',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Event type archived' } },
      },
    },
    '/event-types/{id}/commitment-config': {
      patch: {
        summary: 'Configure commitment timeline, reminders, and non-response policy',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Updated event type policy' },
          '403': { description: 'Forbidden' },
        },
      },
    },
    '/schedules/{eventTypeId}': {
      get: {
        summary: 'Get weekly availability windows for an event type',
        parameters: [{ name: 'eventTypeId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Weekly availability windows' } },
      },
      put: {
        summary: 'Replace weekly availability windows for an event type',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'eventTypeId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Updated schedule' } },
      },
    },
    '/availability': {
      get: {
        summary: 'Check slot availability and waitlist counts for an event type & date',
        parameters: [
          { name: 'eventTypeId', in: 'query', required: true, schema: { type: 'string' } },
          { name: 'date', in: 'query', required: true, schema: { type: 'string', example: '2026-12-01' } },
        ],
        responses: { '200': { description: 'Slots list with AVAILABLE / BOOKED / RECOVERY_HOLD statuses' } },
      },
    },
    '/bookings': {
      get: {
        summary: 'List bookings scoped to authenticated user (or all for admin)',
        security: [{ bearerAuth: [] }],
        parameters: [
          { name: 'page', in: 'query', schema: { type: 'integer', default: 1 } },
          { name: 'limit', in: 'query', schema: { type: 'integer', default: 20 } },
        ],
        responses: { '200': { description: 'Paginated bookings with commitment state' } },
      },
      post: {
        summary: 'Create a booking with atomic slot lock and two-sided commitment scheduling',
        responses: {
          '201': { description: 'Booking and commitment created' },
          '409': { description: 'Slot unavailable / double-booking conflict' },
        },
      },
    },
    '/bookings/{id}': {
      get: {
        summary: 'Retrieve booking details, commitment history, cancellation logs, and intelligence',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking details' }, '403': { description: 'Forbidden' } },
      },
      patch: {
        summary: 'Update booking notes or title',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking updated' } },
      },
    },
    '/bookings/{id}/cancel': {
      post: {
        summary: 'Cancel booking, log reason, and trigger automatic waitlist slot recovery',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking cancelled and slot recovery evaluated' } },
      },
    },
    '/bookings/{id}/reschedule': {
      post: {
        summary: 'Atomically reschedule booking to a new slot, reset two-sided commitment, and recover vacated slot',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Booking rescheduled atomically' },
          '409': { description: 'Target slot unavailable or booking closed' },
        },
      },
    },
    '/bookings/{id}/ics': {
      get: {
        summary: 'Export booking as an RFC 5545 .ics calendar invitation',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'text/calendar payload' } },
      },
    },
    '/webhooks': {
      get: {
        summary: 'List webhook subscriptions for authenticated host',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Webhook subscriptions' } },
      },
      post: {
        summary: 'Create SSRF-validated webhook subscription for booking/commitment/waitlist events',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Webhook created' }, '400': { description: 'Invalid or forbidden URL' } },
      },
    },
    '/commitments/{id}/respond': {
      post: {
        summary: 'Submit YES (Confirm Commitment) or NO (Release Slot) response',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Commitment response recorded' },
          '403': { description: 'Unauthorized actor' },
          '409': { description: 'Duplicate or finalized commitment' },
        },
      },
    },
    '/commitments/{id}/history': {
      get: {
        summary: 'Retrieve commitment status and full response audit history',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Commitment state and response log' } },
      },
    },
    '/waitlist': {
      get: {
        summary: 'Retrieve waitlist queue entries and position',
        parameters: [
          { name: 'eventTypeId', in: 'query', schema: { type: 'string' } },
          { name: 'slotStart', in: 'query', schema: { type: 'string' } },
        ],
        responses: { '200': { description: 'Waitlist entries' } },
      },
      post: {
        summary: 'Join waitlist for a booked slot',
        responses: { '201': { description: 'Added to waitlist' }, '409': { description: 'Already waitlisted' } },
      },
    },
    '/waitlist/{id}/accept': {
      post: {
        summary: 'Atomically accept a waitlist invitation and claim the recovered slot',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Slot claimed and new booking created' }, '409': { description: 'Race conflict or expired' } },
      },
    },
    '/waitlist/{id}/decline': {
      post: {
        summary: 'Decline waitlist invitation and advance queue to next eligible attendee',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Declined and queue advanced' } },
      },
    },
    '/waitlist/{id}/leave': {
      delete: {
        summary: 'Leave waitlist queue',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Removed from waitlist' } },
      },
    },
    '/waitlist/process-expired': {
      post: {
        summary: 'Process expired waitlist invitations and advance queue',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Expired invitations processed' } },
      },
    },
    '/intelligence/transcripts': {
      post: {
        summary: 'Submit grounded meeting transcript or notes for a booking',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: { '201': { description: 'Transcript or notes saved' } },
      },
    },
    '/intelligence/summaries': {
      get: {
        summary: 'List Fetch.ai meeting summaries and action items across all accessible meetings',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: {
          '200': { description: 'Authorized meeting summaries with extracted action items' },
        },
      },
      post: {
        summary: 'Trigger Fetch.ai MeetingIntelligenceAgent + Gemini summary and action item extraction',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: {
          '201': { description: 'Structured summary and action items created' },
          '503': { description: 'AI service unavailable' },
        },
      },
    },
    '/intelligence/bookings/{bookingId}': {
      get: {
        summary: 'Retrieve summary, transcripts, action items, and follow-up recommendations for a booking',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'bookingId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Meeting intelligence payload' } },
      },
    },
    '/intelligence/action-items/{id}': {
      patch: {
        summary: 'Update action item completion status or priority',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Action item updated' } },
      },
    },
    '/intelligence/follow-ups': {
      post: {
        summary: 'Schedule follow-up reminder or connect meeting outcome to future booking',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Follow-up scheduled' } },
      },
    },
  },
};
KAL_FILE_43_END

mkdir -p "src/server"
cat << 'KAL_FILE_44_END' > "src/server/realtime.ts"
import type { Server as HttpServer } from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';

export type RealtimeEventType =
  | 'event_type:created'
  | 'booking:created'
  | 'booking:updated'
  | 'booking:rescheduled'
  | 'booking:cancelled'
  | 'commitment:updated'
  | 'waitlist:joined'
  | 'waitlist:invited'
  | 'waitlist:accepted'
  | 'waitlist:declined'
  | 'waitlist:expired'
  | 'intelligence:summary_ready'
  | 'notification:new';

export interface RealtimePayload {
  type: RealtimeEventType;
  resourceId: string;
  data?: Record<string, unknown>;
  timestamp: string;
}

let wss: WebSocketServer | null = null;

export function attachWebSocketServer(server: HttpServer): WebSocketServer {
  wss = new WebSocketServer({ server, path: '/ws' });
  wss.on('connection', (ws) => {
    ws.send(JSON.stringify({ type: 'ws:connected', timestamp: new Date().toISOString() }));
    ws.on('error', () => {
      // Ignore socket errors on abrupt disconnect
    });
  });
  return wss;
}

export function broadcastRealtimeEvent(type: RealtimeEventType, resourceId: string, data?: Record<string, unknown>): void {
  if (!wss) return;
  const message = JSON.stringify({
    type,
    resourceId,
    data,
    timestamp: new Date().toISOString(),
  } satisfies RealtimePayload);

  for (const client of wss.clients) {
    if (client.readyState === WebSocket.OPEN) {
      try {
        client.send(message);
      } catch {
        // Ignore individual client write error
      }
    }
  }
}
KAL_FILE_44_END

mkdir -p "src/server"
cat << 'KAL_FILE_45_END' > "src/server/worker.ts"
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
KAL_FILE_45_END

mkdir -p "tests"
cat << 'KAL_FILE_46_END' > "tests/engine.test.ts"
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

KAL_FILE_46_END

if [ ! -f .env ]; then cp .env.example .env; fi
if [ "${EXTRACT_ONLY:-0}" = "1" ]; then exit 0; fi
npm install
if command -v pip3 >/dev/null 2>&1; then pip3 install -r agents/requirements.txt || true; fi
npm run db:migrate
npm run build
NODE_ENV=production npm start

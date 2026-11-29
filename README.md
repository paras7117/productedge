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

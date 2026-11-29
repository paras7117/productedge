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

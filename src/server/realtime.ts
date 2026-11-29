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

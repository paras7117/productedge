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

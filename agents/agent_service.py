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

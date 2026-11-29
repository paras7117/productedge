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

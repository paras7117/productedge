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

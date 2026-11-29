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

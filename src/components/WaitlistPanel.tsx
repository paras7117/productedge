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

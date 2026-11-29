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

  return (
    <section id="waitlist-section" className="max-w-[1280px] mx-auto px-6 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-3 mb-5">
          <div>
            <h2 className="font-display text-xl font-semibold text-[#212121]">
              Automatic Waitlist &amp; Slot Recovery Queue
            </h2>
            <p className="text-sm text-[#6b6b6b]">
              Cancelled or expired slots are locked atomically and offered to waitlisted attendees in queue order.
            </p>
          </div>
          <button
            type="button"
            onClick={onRefresh}
            className="inline-flex items-center gap-1.5 bg-white border border-[#dbdbdb] rounded-[10px] px-3 py-1.5 text-xs font-medium text-[#212121] cursor-pointer hover:border-[#212121]"
          >
            <RefreshCw className="w-3.5 h-3.5" />
            <span>Refresh Queue</span>
          </button>
        </div>

        {entries.length === 0 ? (
          <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-6 text-center text-sm text-[#6b6b6b]">
            No active waitlist entries for the selected routing team yet. Click any booked slot in the scheduler to join
            its recovery queue.
          </div>
        ) : (
          <div className="space-y-2.5">
            {entries.map((entry) => {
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
                  className="bg-white border border-[#dbdbdb] rounded-[14px] px-5 py-4 flex flex-wrap items-center justify-between gap-4"
                >
                  <div className="space-y-1">
                    <div className="flex items-center gap-2 text-xs text-[#6b6b6b]">
                      <span className="font-mono font-semibold text-[#212121] tabular-nums">#{entry.position}</span>
                      <span aria-hidden="true">·</span>
                      <span>{entry.priority_tier}</span>
                      <span aria-hidden="true">·</span>
                      <span
                        className={`font-semibold ${
                          entry.status === 'INVITED'
                            ? 'text-[#d97706]'
                            : entry.status === 'ACCEPTED'
                              ? 'text-[#16a34a]'
                              : entry.status === 'DECLINED' || entry.status === 'EXPIRED'
                                ? 'text-[#dc2626]'
                                : 'text-[#575757]'
                        }`}
                      >
                        {entry.status}
                      </span>
                      <span aria-hidden="true">·</span>
                      <span className="tabular-nums">
                        {new Date(entry.slot_start).toUTCString().replace(':00 GMT', ' UTC')}
                      </span>
                    </div>
                    <div className="text-sm font-medium text-[#212121]">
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

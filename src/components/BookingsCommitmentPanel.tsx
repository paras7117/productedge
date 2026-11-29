import React, { useEffect, useState } from 'react';
import {
  AlertTriangle,
  CalendarClock,
  CheckCircle2,
  Clock,
  Download,
  History,
  Sparkles,
  XCircle,
} from 'lucide-react';
import { apiRequest, downloadBookingIcs, type BookingWithCommitment } from '../lib/api.ts';

interface BookingsCommitmentPanelProps {
  bookings: BookingWithCommitment[];
  loading: boolean;
  actorTokens: Record<string, { hostActionToken?: string; attendeeActionToken?: string }>;
  userEmail: string | null;
  onRefresh: () => void;
  onOpenIntelligence: (booking: BookingWithCommitment, token?: string) => void;
  onWaitlistTokenIssued?: (entryId: string, token: string) => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

function formatCountdown(deadlineIso: string, nowMs: number): string {
  const diff = new Date(deadlineIso).getTime() - nowMs;
  if (Number.isNaN(diff)) return '--';
  if (diff <= 0) return 'Deadline passed';
  const totalSec = Math.floor(diff / 1000);
  const hrs = Math.floor(totalSec / 3600);
  const mins = Math.floor((totalSec % 3600) / 60);
  const secs = totalSec % 60;
  return `${String(hrs).padStart(2, '0')}h ${String(mins).padStart(2, '0')}m ${String(secs).padStart(2, '0')}s`;
}

export const BookingsCommitmentPanel: React.FC<BookingsCommitmentPanelProps> = ({
  bookings,
  loading,
  actorTokens,
  userEmail,
  onRefresh,
  onOpenIntelligence,
  onWaitlistTokenIssued,
  onNotify,
}) => {
  const [nowMs, setNowMs] = useState(Date.now());
  const [filter, setFilter] = useState<'ALL' | 'PENDING' | 'COMMITTED' | 'CANCELLED'>('ALL');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [cancelTarget, setCancelTarget] = useState<BookingWithCommitment | null>(null);
  const [cancelReason, setCancelReason] = useState('Schedule conflict — releasing slot');
  const [rescheduleTarget, setRescheduleTarget] = useState<BookingWithCommitment | null>(null);
  const [rescheduleDate, setRescheduleDate] = useState('');
  const [rescheduleTime, setRescheduleTime] = useState('14:00');
  const [rescheduleReason, setRescheduleReason] = useState('Requested new meeting time');
  const [historyTargetId, setHistoryTargetId] = useState<string | null>(null);
  const [historyData, setHistoryData] = useState<any>(null);

  useEffect(() => {
    const timer = setInterval(() => setNowMs(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);

  const filtered = bookings.filter((b) => {
    if (filter === 'ALL') return true;
    if (filter === 'PENDING') return b.commitment_overall_state === 'PENDING';
    if (filter === 'COMMITTED') return b.commitment_overall_state === 'COMMITTED';
    return b.status === 'CANCELLED' || b.commitment_overall_state === 'DECLINED' || b.commitment_overall_state === 'EXPIRED';
  });

  const handleCommitmentRespond = async (
    booking: BookingWithCommitment,
    actorRole: 'HOST' | 'ATTENDEE',
    decision: 'YES' | 'NO'
  ) => {
    if (!booking.commitment_id) return;
    setBusyId(`${booking.id}:${actorRole}`);
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = actorRole === 'HOST' ? tokens?.hostActionToken : tokens?.attendeeActionToken;
      const res = await apiRequest<any>(`/api/commitments/${booking.commitment_id}/respond`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({
          decision,
          actorRole,
          reason: decision === 'NO' ? `${actorRole} released slot via commitment prompt` : undefined,
        }),
      });
      if (res?.recoveryResult?.invitedWaitlistEntry?.id && res?.recoveryResult?.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.recoveryResult.invitedWaitlistEntry.id, res.recoveryResult.waitlistActionToken);
      }
      onNotify(
        'success',
        decision === 'YES'
          ? `${actorRole} commitment confirmed.`
          : `${actorRole} declined commitment. Slot recovery triggered.`
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Commitment update failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleCancelBooking = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!cancelTarget) return;
    setBusyId(cancelTarget.id);
    try {
      const tokens = actorTokens[cancelTarget.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const res = await apiRequest<{
        recoveryInitiated: boolean;
        invitedWaitlistEntry?: { id: string } | null;
        waitlistActionToken?: string;
      }>(`/api/bookings/${cancelTarget.id}/cancel`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({ reason: cancelReason }),
      });
      if (res.invitedWaitlistEntry?.id && res.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.invitedWaitlistEntry.id, res.waitlistActionToken);
      }
      setCancelTarget(null);
      onNotify(
        'success',
        res.recoveryInitiated
          ? 'Booking cancelled. Next eligible waitlist attendee has been invited.'
          : 'Booking cancelled and slot released back to availability.'
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Cancellation failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleRescheduleBooking = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!rescheduleTarget || !rescheduleDate || !rescheduleTime) return;
    setBusyId(rescheduleTarget.id);
    try {
      const tokens = actorTokens[rescheduleTarget.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const newStartIso = new Date(`${rescheduleDate}T${rescheduleTime}:00.000Z`).toISOString();
      const res = await apiRequest<{
        oldSlotRecoveryInitiated: boolean;
        invitedWaitlistEntry?: { id: string } | null;
        waitlistActionToken?: string;
      }>(`/api/bookings/${rescheduleTarget.id}/reschedule`, {
        method: 'POST',
        actionToken,
        body: JSON.stringify({ newStartTime: newStartIso, reason: rescheduleReason }),
      });
      if (res.invitedWaitlistEntry?.id && res.waitlistActionToken) {
        onWaitlistTokenIssued?.(res.invitedWaitlistEntry.id, res.waitlistActionToken);
      }
      setRescheduleTarget(null);
      onNotify(
        'success',
        res.oldSlotRecoveryInitiated
          ? 'Booking rescheduled! Waitlist recovery triggered for the vacated slot.'
          : 'Booking rescheduled and two-sided commitment reset for the new time.'
      );
      onRefresh();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Reschedule failed');
    } finally {
      setBusyId(null);
    }
  };

  const handleExportIcs = async (booking: BookingWithCommitment) => {
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      await downloadBookingIcs(booking.id, actionToken);
      onNotify('success', 'Downloaded .ics calendar invitation.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Calendar export failed');
    }
  };

  const handleLoadHistory = async (booking: BookingWithCommitment) => {
    if (historyTargetId === booking.id) {
      setHistoryTargetId(null);
      return;
    }
    try {
      const tokens = actorTokens[booking.id];
      const actionToken = tokens?.attendeeActionToken || tokens?.hostActionToken;
      const data = await apiRequest<any>(`/api/bookings/${booking.id}`, { actionToken });
      setHistoryData(data);
      setHistoryTargetId(booking.id);
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Unable to load booking history');
    }
  };

  return (
    <section id="bookings-section" className="max-w-[1280px] mx-auto px-6 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-4 mb-5">
          <div>
            <h2 className="font-display text-xl font-semibold text-[#212121]">
              Commitment Engine &amp; Active Bookings
            </h2>
            <p className="text-sm text-[#6b6b6b]">
              Two-sided verification before meetings begin. Both host and attendee must confirm YES for Green status.
            </p>
          </div>

          <div className="flex items-center gap-1 p-1 bg-white border border-[#dbdbdb] rounded-[10px]">
            {(['ALL', 'PENDING', 'COMMITTED', 'CANCELLED'] as const).map((tab) => (
              <button
                key={tab}
                type="button"
                onClick={() => setFilter(tab)}
                className={`px-3 py-1.5 text-xs font-medium rounded-[7px] transition-colors cursor-pointer ${
                  filter === tab ? 'bg-[#212121] text-white' : 'text-[#575757] hover:text-[#212121]'
                }`}
              >
                {tab === 'ALL'
                  ? 'All'
                  : tab === 'PENDING'
                    ? 'Awaiting'
                    : tab === 'COMMITTED'
                      ? 'Green'
                      : 'Cancelled'}
              </button>
            ))}
          </div>
        </div>

        {loading ? (
          <div className="space-y-3">
            {[1, 2].map((i) => (
              <div key={i} className="h-28 bg-white border border-[#dbdbdb] rounded-[14px] animate-pulse" />
            ))}
          </div>
        ) : filtered.length === 0 ? (
          <div className="bg-white border border-[#dbdbdb] rounded-[14px] p-8 text-center">
            <p className="text-sm text-[#575757] mb-2">
              {bookings.length === 0
                ? 'No bookings found for your account yet. Select any open slot above to create your first booking.'
                : 'No bookings match the selected commitment filter.'}
            </p>
          </div>
        ) : (
          <div className="space-y-3">
            {filtered.map((booking) => {
              const signal = booking.color_signal || 'YELLOW';
              const overall = booking.commitment_overall_state || booking.commitment_status || 'PENDING';
              const deadline = booking.commitment_deadline_at || booking.commitment_deadline;
              const tokens = actorTokens[booking.id];
              const isHostOwner =
                Boolean(tokens?.hostActionToken) ||
                (userEmail && booking.host_email && userEmail.toLowerCase() === booking.host_email.toLowerCase());
              const isAttendeeOwner =
                Boolean(tokens?.attendeeActionToken) ||
                (userEmail && booking.attendee_email.toLowerCase() === userEmail.toLowerCase());
              const isCancelledOrFinal = booking.status === 'CANCELLED' || overall === 'DECLINED' || overall === 'EXPIRED';

              const statusDisplay =
                signal === 'GREEN'
                  ? { label: 'GREEN · Fully Committed', color: 'text-[#16a34a]', Icon: CheckCircle2 }
                  : signal === 'RED' || isCancelledOrFinal
                    ? { label: `RED · ${overall}`, color: 'text-[#dc2626]', Icon: XCircle }
                    : { label: 'YELLOW · Awaiting Response', color: 'text-[#d97706]', Icon: AlertTriangle };

              const StatusIcon = statusDisplay.Icon;

              return (
                <div
                  key={booking.id}
                  className="bg-white border border-[#dbdbdb] rounded-[14px] p-5 transition-colors"
                >
                  <div className="flex flex-wrap items-start justify-between gap-4">
                    <div className="space-y-1">
                      <div className="flex flex-wrap items-center gap-2 text-xs">
                        <span className={`inline-flex items-center gap-1.5 font-semibold ${statusDisplay.color}`}>
                          <StatusIcon className="w-3.5 h-3.5" />
                          <span>{statusDisplay.label}</span>
                        </span>
                        <span aria-hidden="true" className="text-[#c2c2c2]">·</span>
                        <span className="text-[#6b6b6b]">{booking.team_name || 'Kal.com'}</span>
                        <span aria-hidden="true" className="text-[#c2c2c2]">·</span>
                        <span className="text-[#6b6b6b] tabular-nums">
                          {new Date(booking.start_time).toUTCString().replace(':00 GMT', ' UTC')}
                        </span>
                      </div>

                      <h3 className="font-display text-lg font-semibold text-[#212121]">{booking.title}</h3>
                      <div className="text-xs text-[#575757]">
                        Host: {booking.host_email || 'Host'} <span aria-hidden="true">·</span> Attendee:{' '}
                        {booking.attendee_name} ({booking.attendee_email})
                        <span aria-hidden="true"> · </span>
                        Calendar: {booking.calendar_sync_status}
                      </div>
                    </div>

                    <div className="text-right">
                      <div className="inline-flex items-center gap-1.5 text-xs text-[#6b6b6b]">
                        <Clock className="w-3.5 h-3.5" />
                        <span>Commitment Countdown</span>
                      </div>
                      <div className="font-mono text-sm font-semibold text-[#212121] tabular-nums mt-0.5">
                        {overall === 'PENDING' ? formatCountdown(deadline, nowMs) : overall}
                      </div>
                    </div>
                  </div>

                  {/* Two-Sided Commitment Prompt Row */}
                  <div className="mt-4 pt-4 border-t border-[#f2f2f2] grid grid-cols-1 md:grid-cols-2 gap-3">
                    {/* Host side */}
                    <div className="flex flex-wrap items-center justify-between gap-2 bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5">
                      <div>
                        <div className="text-xs text-[#6b6b6b]">Host Commitment</div>
                        <div className="text-sm font-semibold text-[#212121]">
                          {booking.host_status || 'PENDING'}
                        </div>
                      </div>
                      {overall === 'PENDING' && booking.host_status === 'PENDING' && isHostOwner && (
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:HOST`}
                            onClick={() => handleCommitmentRespond(booking, 'HOST', 'YES')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white hover:bg-[#333] cursor-pointer"
                          >
                            YES — Confirm
                          </button>
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:HOST`}
                            onClick={() => handleCommitmentRespond(booking, 'HOST', 'NO')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#dc2626] hover:border-[#dc2626] cursor-pointer"
                          >
                            NO — Release
                          </button>
                        </div>
                      )}
                    </div>

                    {/* Attendee side */}
                    <div className="flex flex-wrap items-center justify-between gap-2 bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5">
                      <div>
                        <div className="text-xs text-[#6b6b6b]">Attendee Commitment</div>
                        <div className="text-sm font-semibold text-[#212121]">
                          {booking.attendee_status || 'PENDING'}
                        </div>
                      </div>
                      {overall === 'PENDING' && booking.attendee_status === 'PENDING' && isAttendeeOwner && (
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:ATTENDEE`}
                            onClick={() => handleCommitmentRespond(booking, 'ATTENDEE', 'YES')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-[#212121] text-white hover:bg-[#333] cursor-pointer"
                          >
                            YES — Confirm
                          </button>
                          <button
                            type="button"
                            disabled={busyId === `${booking.id}:ATTENDEE`}
                            onClick={() => handleCommitmentRespond(booking, 'ATTENDEE', 'NO')}
                            className="px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#dc2626] hover:border-[#dc2626] cursor-pointer"
                          >
                            NO — Release
                          </button>
                        </div>
                      )}
                    </div>
                  </div>

                  {/* Secondary Actions */}
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        onClick={() =>
                          onOpenIntelligence(booking, tokens?.attendeeActionToken || tokens?.hostActionToken)
                        }
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#212121] hover:border-[#212121] cursor-pointer"
                      >
                        <Sparkles className="w-3.5 h-3.5 text-[#e8602a]" />
                        <span>Meeting Intelligence</span>
                      </button>

                      <button
                        type="button"
                        onClick={() => handleLoadHistory(booking)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#575757] hover:text-[#212121] cursor-pointer"
                      >
                        <History className="w-3.5 h-3.5" />
                        <span>{historyTargetId === booking.id ? 'Hide History' : 'Commitment History'}</span>
                      </button>

                      {(isHostOwner || isAttendeeOwner) && (
                        <button
                          type="button"
                          onClick={() => handleExportIcs(booking)}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium rounded-[8px] bg-white border border-[#dbdbdb] text-[#575757] hover:text-[#212121] cursor-pointer"
                        >
                          <Download className="w-3.5 h-3.5" />
                          <span>.ics</span>
                        </button>
                      )}
                    </div>

                    {!isCancelledOrFinal && (isHostOwner || isAttendeeOwner) && (
                      <div className="flex items-center gap-3">
                        <button
                          type="button"
                          onClick={() => {
                            setRescheduleTarget(booking);
                            setRescheduleDate(new Date(booking.start_time).toISOString().slice(0, 10));
                            setRescheduleTime(new Date(booking.start_time).toISOString().slice(11, 16));
                          }}
                          className="inline-flex items-center gap-1 text-xs font-medium text-[#212121] hover:underline cursor-pointer"
                        >
                          <CalendarClock className="w-3.5 h-3.5" />
                          <span>Reschedule</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setCancelTarget(booking)}
                          className="text-xs font-medium text-[#dc2626] hover:underline cursor-pointer"
                        >
                          Cancel Booking
                        </button>
                      </div>
                    )}
                  </div>

                  {/* Inline History Drawer */}
                  {historyTargetId === booking.id && historyData && (
                    <div className="mt-4 pt-4 border-t border-[#f2f2f2] text-xs space-y-2 text-[#575757]">
                      <div className="font-semibold text-[#212121]">Commitment &amp; Recovery Audit Trail</div>
                      {historyData.commitmentResponses?.length === 0 && historyData.cancellationLogs?.length === 0 ? (
                        <div>No responses or cancellations recorded yet.</div>
                      ) : (
                        <>
                          {historyData.commitmentResponses?.map((r: any) => (
                            <div key={r.id} className="flex items-center justify-between bg-[#f7f7f7] px-3 py-1.5 rounded-[8px]">
                              <span>
                                {r.actor_role} ({r.actor_email}) responded <strong>{r.decision}</strong>
                                {r.reason ? ` — ${r.reason}` : ''}
                              </span>
                              <span className="font-mono tabular-nums">{r.responded_at}</span>
                            </div>
                          ))}
                          {historyData.cancellationLogs?.map((c: any) => (
                            <div key={c.id} className="flex items-center justify-between bg-[#fdf5f2] px-3 py-1.5 rounded-[8px] text-[#782b0d]">
                              <span>
                                Cancelled by {c.actor_role} ({c.trigger_source}): {c.reason} ·{' '}
                                {c.recovery_initiated ? 'Waitlist recovery triggered' : 'Slot released'}
                              </span>
                              <span className="font-mono tabular-nums">{c.created_at}</span>
                            </div>
                          ))}
                        </>
                      )}
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>

      {/* Cancel Booking Modal */}
      {cancelTarget && (
        <div className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4">
          <form
            onSubmit={handleCancelBooking}
            className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-md w-full p-6 space-y-4 shadow-xl"
          >
            <h3 className="font-display text-lg font-semibold text-[#212121]">Cancel Booking &amp; Recover Slot</h3>
            <p className="text-sm text-[#575757]">
              Cancelling <strong>{cancelTarget.title}</strong> will release the slot and automatically invite the next
              eligible waitlisted attendee if any exist.
            </p>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Cancellation Reason</label>
              <input
                type="text"
                required
                value={cancelReason}
                onChange={(e) => setCancelReason(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setCancelTarget(null)}
                className="px-4 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer"
              >
                Keep Meeting
              </button>
              <button
                type="submit"
                disabled={busyId === cancelTarget.id}
                className="px-4 py-2 text-sm font-medium rounded-[10px] bg-[#dc2626] text-white hover:bg-[#b91c1c] cursor-pointer"
              >
                {busyId === cancelTarget.id ? 'Cancelling...' : 'Confirm Cancellation'}
              </button>
            </div>
          </form>
        </div>
      )}
      {/* Reschedule Booking Modal */}
      {rescheduleTarget && (
        <div className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4">
          <form
            onSubmit={handleRescheduleBooking}
            className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-md w-full p-6 space-y-4 shadow-xl"
          >
            <h3 className="font-display text-lg font-semibold text-[#212121]">Reschedule Meeting</h3>
            <p className="text-sm text-[#575757]">
              Moving <strong>{rescheduleTarget.title}</strong> atomically releases your current slot to any waitlisted
              attendees and resets commitment verification for the new time.
            </p>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="block text-xs text-[#575757] mb-1">New Date (UTC)</label>
                <input
                  type="date"
                  required
                  value={rescheduleDate}
                  onChange={(e) => setRescheduleDate(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">New Time (UTC)</label>
                <input
                  type="time"
                  required
                  value={rescheduleTime}
                  onChange={(e) => setRescheduleTime(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Reason</label>
              <input
                type="text"
                value={rescheduleReason}
                onChange={(e) => setRescheduleReason(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setRescheduleTarget(null)}
                className="px-4 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer"
              >
                Keep Current Time
              </button>
              <button
                type="submit"
                disabled={busyId === rescheduleTarget.id}
                className="btn-kal btn-kal-sm btn-kal-dark"
              >
                {busyId === rescheduleTarget.id ? 'Rescheduling...' : 'Confirm Reschedule'}
              </button>
            </div>
          </form>
        </div>
      )}
    </section>
  );
};

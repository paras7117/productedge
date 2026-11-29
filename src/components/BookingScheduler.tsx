import React, { useEffect, useState } from 'react';
import { Calendar, Clock, ShieldCheck, SlidersHorizontal, Users } from 'lucide-react';
import { apiRequest, type EventType, type SlotAvailability } from '../lib/api.ts';

interface BookingSchedulerProps {
  eventTypes: EventType[];
  selectedEventType: EventType | null;
  onSelectEventType: (et: EventType) => void;
  userEmail: string | null;
  userName: string | null;
  isSignedIn: boolean;
  refreshSignal: number;
  prefillTitle?: string;
  onBookingCreated: (payload: {
    booking: any;
    commitment: any;
    hostActionToken: string;
    attendeeActionToken: string;
  }) => void;
  onWaitlistJoined: (entry: any) => void;
  onEventTypeUpdated: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

export const BookingScheduler: React.FC<BookingSchedulerProps> = ({
  eventTypes,
  selectedEventType,
  onSelectEventType,
  userEmail,
  userName,
  isSignedIn,
  refreshSignal,
  prefillTitle,
  onBookingCreated,
  onWaitlistJoined,
  onEventTypeUpdated,
  onNotify,
}) => {
  const [dateStr, setDateStr] = useState<string>(() => {
    const d = new Date();
    d.setDate(d.getDate() + 2);
    return d.toISOString().slice(0, 10);
  });
  const [slots, setSlots] = useState<SlotAvailability[]>([]);
  const [loadingSlots, setLoadingSlots] = useState(false);
  const [selectedSlot, setSelectedSlot] = useState<SlotAvailability | null>(null);

  const [attendeeName, setAttendeeName] = useState(userName || '');
  const [attendeeEmail, setAttendeeEmail] = useState(userEmail || '');
  const [meetingTitle, setMeetingTitle] = useState('');
  const [notes, setNotes] = useState('');
  const [priorityTier, setPriorityTier] = useState<'STANDARD' | 'VIP' | 'URGENT'>('STANDARD');
  const [submitting, setSubmitting] = useState(false);

  // Policy config modal state
  const [showPolicyEditor, setShowPolicyEditor] = useState(false);
  const [leadHours, setLeadHours] = useState(24);
  const [reminderHours, setReminderHours] = useState(4);
  const [nonResponsePolicy, setNonResponsePolicy] = useState<
    'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY'
  >('AUTO_CANCEL_AND_RECOVER');
  const [waitlistAcceptMins, setWaitlistAcceptMins] = useState(30);
  const [waitlistPriorityMode, setWaitlistPriorityMode] = useState<'FIFO' | 'PRIORITY_FIRST'>('FIFO');

  useEffect(() => {
    if (userEmail && !attendeeEmail) setAttendeeEmail(userEmail);
    if (userName && !attendeeName) setAttendeeName(userName);
  }, [userEmail, userName]);

  useEffect(() => {
    if (prefillTitle) {
      setMeetingTitle(prefillTitle);
    }
  }, [prefillTitle]);

  useEffect(() => {
    if (selectedEventType) {
      setLeadHours(selectedEventType.commitment_lead_hours);
      setReminderHours(selectedEventType.reminder_lead_hours);
      setNonResponsePolicy(selectedEventType.non_response_policy);
      setWaitlistAcceptMins(selectedEventType.waitlist_accept_minutes);
      setWaitlistPriorityMode(selectedEventType.waitlist_priority_mode);
      if (!prefillTitle) {
        setMeetingTitle(selectedEventType.title);
      }
    }
  }, [selectedEventType, prefillTitle]);

  useEffect(() => {
    if (!selectedEventType) return;
    let cancelled = false;
    setLoadingSlots(true);
    apiRequest<{ slots: SlotAvailability[] }>(
      `/api/availability?eventTypeId=${encodeURIComponent(selectedEventType.id)}&date=${encodeURIComponent(dateStr)}`
    )
      .then((res) => {
        if (!cancelled) {
          setSlots(res.slots);
          if (selectedSlot) {
            const refreshed = res.slots.find((s) => s.startTime === selectedSlot.startTime) || null;
            setSelectedSlot(refreshed);
          }
        }
      })
      .catch((err) => {
        if (!cancelled) onNotify('error', err instanceof Error ? err.message : 'Failed to load availability');
      })
      .finally(() => {
        if (!cancelled) setLoadingSlots(false);
      });

    return () => {
      cancelled = true;
    };
  }, [selectedEventType?.id, dateStr, refreshSignal]);

  const handleBookOrWaitlist = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType || !selectedSlot) return;
    if (!attendeeName.trim() || !attendeeEmail.trim()) {
      onNotify('error', 'Please enter your name and email address.');
      return;
    }

    setSubmitting(true);
    try {
      if (selectedSlot.status === 'AVAILABLE') {
        const res = await apiRequest<{
          booking: any;
          commitment: any;
          hostActionToken: string;
          attendeeActionToken: string;
        }>('/api/bookings', {
          method: 'POST',
          body: JSON.stringify({
            eventTypeId: selectedEventType.id,
            startTime: selectedSlot.startTime,
            attendeeName: attendeeName.trim(),
            attendeeEmail: attendeeEmail.trim(),
            title: meetingTitle.trim() || selectedEventType.title,
            notes: notes.trim(),
            timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
          }),
        });
        onBookingCreated(res);
        setNotes('');
        onNotify('success', 'Meeting booked. Two-sided commitment requests dispatched to Host and Attendee.');
      } else {
        const res = await apiRequest<{ entry: any }>('/api/waitlist', {
          method: 'POST',
          body: JSON.stringify({
            eventTypeId: selectedEventType.id,
            slotStart: selectedSlot.startTime,
            slotEnd: selectedSlot.endTime,
            name: attendeeName.trim(),
            email: attendeeEmail.trim(),
            priorityTier,
          }),
        });
        onWaitlistJoined(res.entry);
        onNotify(
          'success',
          `Added to waitlist at position #${res.entry.position}. You will be automatically invited if the slot opens.`
        );
      }
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Action failed');
    } finally {
      setSubmitting(false);
    }
  };

  const handleSavePolicy = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType) return;
    setSubmitting(true);
    try {
      await apiRequest(`/api/event-types/${selectedEventType.id}/commitment-config`, {
        method: 'PATCH',
        body: JSON.stringify({
          commitmentLeadHours: Number(leadHours),
          reminderLeadHours: Number(reminderHours),
          nonResponsePolicy,
          waitlistAcceptMinutes: Number(waitlistAcceptMins),
          waitlistPriorityMode,
        }),
      });
      setShowPolicyEditor(false);
      onEventTypeUpdated();
      onNotify('success', 'Commitment & waitlist recovery policy updated.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update policy');
    } finally {
      setSubmitting(false);
    }
  };

  if (!selectedEventType) return null;

  return (
    <section id="scheduler-section" className="max-w-[1280px] mx-auto px-6 pb-8">
      <div className="kal-card">
        <div className="flex flex-wrap items-center justify-between gap-4 mb-5">
          <div>
            <div className="flex items-center gap-2 text-xs text-[#6b6b6b] mb-1">
              <span>{selectedEventType.team_name}</span>
              <span aria-hidden="true">·</span>
              <span>{selectedEventType.team_url}</span>
              <span aria-hidden="true">·</span>
              <span className="tabular-nums">{selectedEventType.duration_minutes} min</span>
            </div>
            <h2 className="font-display text-xl font-semibold text-[#212121]">{selectedEventType.title}</h2>
          </div>

          <div className="flex items-center gap-3">
            <select
              aria-label="Select team routing event type"
              value={selectedEventType.id}
              onChange={(e) => {
                const found = eventTypes.find((item) => item.id === e.target.value);
                if (found) onSelectEventType(found);
              }}
              className="bg-white border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121] focus:outline-none focus:border-[#212121]"
            >
              {eventTypes.map((et) => (
                <option key={et.id} value={et.id}>
                  {et.team_name} — {et.title}
                </option>
              ))}
            </select>

            {isSignedIn && (
              <button
                type="button"
                onClick={() => setShowPolicyEditor((v) => !v)}
                className="inline-flex items-center gap-2 bg-white border border-[#dbdbdb] hover:border-[#9e9e9e] rounded-[10px] px-3.5 py-2 text-sm font-medium text-[#212121] transition-colors cursor-pointer"
              >
                <SlidersHorizontal className="w-4 h-4" />
                <span>Commitment Policy</span>
              </button>
            )}
          </div>
        </div>

        {showPolicyEditor && (
          <form
            onSubmit={handleSavePolicy}
            className="bg-white border border-[#dbdbdb] rounded-[14px] p-5 mb-5 grid grid-cols-1 md:grid-cols-3 gap-4"
          >
            <div>
              <label className="block text-xs text-[#575757] mb-1">Commitment Deadline (hours before start)</label>
              <input
                type="number"
                min={0}
                max={720}
                value={leadHours}
                onChange={(e) => setLeadHours(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Reminder Lead (hours before deadline)</label>
              <input
                type="number"
                min={0}
                max={168}
                value={reminderHours}
                onChange={(e) => setReminderHours(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Non-Response Expiration Policy</label>
              <select
                value={nonResponsePolicy}
                onChange={(e) => setNonResponsePolicy(e.target.value as any)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              >
                <option value="AUTO_CANCEL_AND_RECOVER">Auto-Cancel &amp; Recover Waitlist</option>
                <option value="AUTO_CANCEL_NO_RECOVER">Auto-Cancel &amp; Release Slot</option>
                <option value="NOTIFY_HOST_ONLY">Notify Host Only (Retain Hold)</option>
              </select>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Waitlist Accept Window (minutes)</label>
              <input
                type="number"
                min={1}
                max={1440}
                value={waitlistAcceptMins}
                onChange={(e) => setWaitlistAcceptMins(Number(e.target.value))}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
              />
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Waitlist Queue Rule</label>
              <select
                value={waitlistPriorityMode}
                onChange={(e) => setWaitlistPriorityMode(e.target.value as any)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              >
                <option value="FIFO">FIFO (First-In, First-Out)</option>
                <option value="PRIORITY_FIRST">Priority Tier First (VIP/Urgent)</option>
              </select>
            </div>
            <div className="flex items-end gap-2">
              <button type="submit" disabled={submitting} className="btn-kal btn-kal-sm btn-kal-dark">
                {submitting ? 'Saving...' : 'Save Policy'}
              </button>
              <button
                type="button"
                onClick={() => setShowPolicyEditor(false)}
                className="px-3 py-2 text-sm text-[#575757] hover:text-[#212121] cursor-pointer"
              >
                Cancel
              </button>
            </div>
          </form>
        )}

        <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
          {/* Left: Date & Available/Booked Slots */}
          <div className="lg:col-span-7 bg-white border border-[#dbdbdb] rounded-[14px] p-5">
            <div className="flex flex-wrap items-center justify-between gap-3 mb-4">
              <div className="flex items-center gap-2 text-sm font-medium text-[#212121]">
                <Calendar className="w-4 h-4 text-[#575757]" />
                <span>Select Date &amp; Time Slot (UTC)</span>
              </div>
              <input
                type="date"
                aria-label="Booking date"
                value={dateStr}
                onChange={(e) => {
                  setDateStr(e.target.value);
                  setSelectedSlot(null);
                }}
                className="border border-[#dbdbdb] rounded-[10px] px-3 py-1.5 text-sm text-[#212121] tabular-nums"
              />
            </div>

            {loadingSlots ? (
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {Array.from({ length: 8 }).map((_, idx) => (
                  <div key={idx} className="h-14 bg-[#f7f7f7] border border-[#dbdbdb] rounded-[10px] animate-pulse" />
                ))}
              </div>
            ) : slots.length === 0 ? (
              <div className="py-10 text-center text-sm text-[#6b6b6b]">
                No availability windows configured for this date.
              </div>
            ) : (
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {slots.map((slot) => {
                  const isSelected = selectedSlot?.startTime === slot.startTime;
                  const timeLabel = new Date(slot.startTime).toISOString().slice(11, 16);
                  const isBooked = slot.status !== 'AVAILABLE';
                  return (
                    <button
                      key={slot.startTime}
                      type="button"
                      onClick={() => setSelectedSlot(slot)}
                      className={`p-2.5 rounded-[10px] border text-left transition-all cursor-pointer ${
                        isSelected
                          ? 'bg-[#212121] text-white border-[#212121]'
                          : isBooked
                            ? 'bg-[#fdf5f2] text-[#38170a] border-[#f5d0c1] hover:border-[#e8602a]'
                            : 'bg-white text-[#212121] border-[#dbdbdb] hover:border-[#212121]'
                      }`}
                    >
                      <div className="font-mono text-sm font-semibold tabular-nums">{timeLabel}</div>
                      <div
                        className={`text-[11px] mt-0.5 ${
                          isSelected ? 'text-neutral-300' : isBooked ? 'text-[#c14615]' : 'text-[#6b6b6b]'
                        }`}
                      >
                        {slot.status === 'AVAILABLE'
                          ? 'Open slot'
                          : slot.status === 'RECOVERY_HOLD'
                            ? `Recovery hold · ${slot.waitlistCount} queued`
                            : `Booked · ${slot.waitlistCount} waitlisted`}
                      </div>
                    </button>
                  );
                })}
              </div>
            )}

            <div className="mt-4 pt-3 border-t border-[#f2f2f2] flex flex-wrap items-center gap-4 text-xs text-[#6b6b6b]">
              <span className="inline-flex items-center gap-1.5">
                <ShieldCheck className="w-3.5 h-3.5 text-[#22c55e]" />
                Two-sided confirmation required {selectedEventType.commitment_lead_hours}h before start
              </span>
              <span aria-hidden="true">·</span>
              <span>Policy: {selectedEventType.non_response_policy.replace(/_/g, ' ')}</span>
            </div>
          </div>

          {/* Right: Booking or Join Waitlist Form */}
          <div className="lg:col-span-5 bg-white border border-[#dbdbdb] rounded-[14px] p-5">
            {!selectedSlot ? (
              <div className="h-full flex flex-col justify-center items-start py-6">
                <Clock className="w-6 h-6 text-[#808080] mb-3" />
                <h3 className="font-display text-base font-semibold text-[#212121] mb-1">Choose a time slot</h3>
                <p className="text-sm text-[#6b6b6b]">
                  Select any open slot to schedule with two-sided commitment tracking, or select a booked slot to join
                  the automatic recovery waitlist.
                </p>
              </div>
            ) : (
              <form onSubmit={handleBookOrWaitlist} className="space-y-3.5">
                <div className="pb-3 border-b border-[#f2f2f2]">
                  <div className="text-xs text-[#6b6b6b]">
                    {selectedSlot.status === 'AVAILABLE' ? 'New Booking' : 'Slot Occupied — Waitlist Recovery'}
                  </div>
                  <div className="font-display text-base font-semibold text-[#212121] tabular-nums">
                    {new Date(selectedSlot.startTime).toUTCString().replace(':00 GMT', ' UTC')}
                  </div>
                </div>

                <div>
                  <label className="block text-xs text-[#575757] mb-1">Your Name</label>
                  <input
                    type="text"
                    required
                    value={attendeeName}
                    onChange={(e) => setAttendeeName(e.target.value)}
                    placeholder="Alex Rivera"
                    className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                  />
                </div>

                <div>
                  <label className="block text-xs text-[#575757] mb-1">Email Address</label>
                  <input
                    type="email"
                    required
                    value={attendeeEmail}
                    onChange={(e) => setAttendeeEmail(e.target.value)}
                    placeholder="alex@company.com"
                    className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                  />
                </div>

                {selectedSlot.status === 'AVAILABLE' ? (
                  <>
                    <div>
                      <label className="block text-xs text-[#575757] mb-1">Meeting Title</label>
                      <input
                        type="text"
                        required
                        value={meetingTitle}
                        onChange={(e) => setMeetingTitle(e.target.value)}
                        className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                      />
                    </div>
                    <div>
                      <label className="block text-xs text-[#575757] mb-1">Agenda / Notes (optional)</label>
                      <textarea
                        rows={2}
                        value={notes}
                        onChange={(e) => setNotes(e.target.value)}
                        placeholder="Goals, topics, or context..."
                        className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                      />
                    </div>
                  </>
                ) : (
                  <div>
                    <label className="block text-xs text-[#575757] mb-1">Waitlist Priority Tier</label>
                    <select
                      value={priorityTier}
                      onChange={(e) => setPriorityTier(e.target.value as any)}
                      className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm text-[#212121]"
                    >
                      <option value="STANDARD">Standard (FIFO Order)</option>
                      <option value="VIP">VIP Priority</option>
                      <option value="URGENT">Urgent Priority</option>
                    </select>
                  </div>
                )}

                <button
                  type="submit"
                  disabled={submitting}
                  className="w-full btn-kal btn-kal-sm btn-kal-dark py-2.5"
                >
                  {submitting
                    ? 'Processing...'
                    : selectedSlot.status === 'AVAILABLE'
                      ? 'Confirm Booking & Schedule Commitment'
                      : 'Join Recovery Waitlist'}
                </button>
              </form>
            )}
          </div>
        </div>
      </div>
    </section>
  );
};

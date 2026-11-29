import React, { useEffect, useState } from 'react';
import { CalendarClock, Plus, Trash2, Webhook, X } from 'lucide-react';
import { apiRequest, type EventType } from '../lib/api.ts';

interface ScheduleWindow {
  id?: string;
  dayOfWeek: number;
  startTime: string;
  endTime: string;
  timezone: string;
}

interface WebhookItem {
  id: string;
  subscriber_url: string;
  event_triggers_json: string;
  active: number;
}

interface HostConsoleModalProps {
  open: boolean;
  onClose: () => void;
  eventTypes: EventType[];
  selectedEventType: EventType | null;
  onRefreshCatalog: () => void;
  onNotify: (kind: 'success' | 'error', text: string) => void;
}

const DAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

export const HostConsoleModal: React.FC<HostConsoleModalProps> = ({
  open,
  onClose,
  selectedEventType,
  onRefreshCatalog,
  onNotify,
}) => {
  const [tab, setTab] = useState<'CREATE_EVENT' | 'SCHEDULE' | 'WEBHOOKS'>('CREATE_EVENT');
  const [busy, setBusy] = useState(false);

  // Create event type form
  const [title, setTitle] = useState('');
  const [slug, setSlug] = useState('');
  const [teamName, setTeamName] = useState('Solutions');
  const [durationMinutes, setDurationMinutes] = useState(30);
  const [description, setDescription] = useState('Streamlined meeting with two-sided commitment verification.');
  const [leadHours, setLeadHours] = useState(24);
  const [policy, setPolicy] = useState<'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY'>(
    'AUTO_CANCEL_AND_RECOVER'
  );

  // Weekly availability schedule
  const [windows, setWindows] = useState<ScheduleWindow[]>([]);
  const [loadingSchedule, setLoadingSchedule] = useState(false);

  // Webhooks
  const [webhooks, setWebhooks] = useState<WebhookItem[]>([]);
  const [webhookUrl, setWebhookUrl] = useState('');

  useEffect(() => {
    if (!open) return;
    if (tab === 'SCHEDULE' && selectedEventType) {
      setLoadingSchedule(true);
      apiRequest<{
        availability: Array<{ id: string; day_of_week: number; start_time: string; end_time: string; timezone: string }>;
      }>(`/api/schedules/${encodeURIComponent(selectedEventType.id)}`)
        .then((res) => {
          setWindows(
            res.availability.map((w) => ({
              id: w.id,
              dayOfWeek: w.day_of_week,
              startTime: w.start_time,
              endTime: w.end_time,
              timezone: w.timezone,
            }))
          );
        })
        .catch((err) => onNotify('error', err instanceof Error ? err.message : 'Failed to load schedule'))
        .finally(() => setLoadingSchedule(false));
    } else if (tab === 'WEBHOOKS') {
      apiRequest<{ webhooks: WebhookItem[] }>('/api/webhooks')
        .then((res) => setWebhooks(res.webhooks))
        .catch(() => setWebhooks([]));
    }
  }, [open, tab, selectedEventType?.id]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  const handleCreateEventType = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim() || !slug.trim()) return;
    setBusy(true);
    try {
      await apiRequest('/api/event-types', {
        method: 'POST',
        body: JSON.stringify({
          title: title.trim(),
          slug: slug.trim(),
          teamName: teamName.trim() || 'Team',
          durationMinutes: Number(durationMinutes),
          description: description.trim(),
          commitmentLeadHours: Number(leadHours),
          nonResponsePolicy: policy,
        }),
      });
      setTitle('');
      setSlug('');
      onNotify('success', 'Event type created with default weekly availability and commitment policy.');
      onRefreshCatalog();
      onClose();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to create event type');
    } finally {
      setBusy(false);
    }
  };

  const handleSaveSchedule = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedEventType) return;
    setBusy(true);
    try {
      await apiRequest(`/api/schedules/${encodeURIComponent(selectedEventType.id)}`, {
        method: 'PUT',
        body: JSON.stringify({
          windows: windows.map((w) => ({
            dayOfWeek: Number(w.dayOfWeek),
            startTime: w.startTime,
            endTime: w.endTime,
            timezone: w.timezone || 'UTC',
          })),
        }),
      });
      onNotify('success', 'Weekly availability schedule updated.');
      onRefreshCatalog();
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to update schedule');
    } finally {
      setBusy(false);
    }
  };

  const handleCreateWebhook = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!webhookUrl.trim()) return;
    setBusy(true);
    try {
      const res = await apiRequest<{ webhook: WebhookItem }>('/api/webhooks', {
        method: 'POST',
        body: JSON.stringify({
          subscriberUrl: webhookUrl.trim(),
          eventTypeId: selectedEventType?.id || null,
          eventTriggers: ['BOOKING_CREATED', 'BOOKING_RESCHEDULED', 'BOOKING_CANCELLED', 'COMMITMENT_CONFIRMED'],
        }),
      });
      setWebhooks((prev) => [res.webhook, ...prev]);
      setWebhookUrl('');
      onNotify('success', 'Webhook subscription registered.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to create webhook');
    } finally {
      setBusy(false);
    }
  };

  const handleDeleteWebhook = async (id: string) => {
    try {
      await apiRequest(`/api/webhooks/${id}`, { method: 'DELETE' });
      setWebhooks((prev) => prev.filter((w) => w.id !== id));
      onNotify('success', 'Webhook removed.');
    } catch (err) {
      onNotify('error', err instanceof Error ? err.message : 'Failed to delete webhook');
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 bg-black/40 flex items-center justify-center p-4"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="bg-white border border-[#dbdbdb] rounded-[22px] max-w-2xl w-full p-6 shadow-xl max-h-[90vh] overflow-y-auto space-y-5">
        <div className="flex items-center justify-between border-b border-[#f2f2f2] pb-3">
          <div>
            <h2 className="font-display text-lg font-semibold text-[#212121]">Host Event &amp; Availability Console</h2>
            <p className="text-xs text-[#6b6b6b]">Manage Cal.com event types, weekly schedules, and webhooks.</p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close host console"
            className="p-2 rounded-[8px] hover:bg-[#f2f2f2] text-[#575757] cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="flex items-center gap-1 p-1 bg-[#f7f7f7] border border-[#dbdbdb] rounded-[10px] w-fit">
          <button
            type="button"
            onClick={() => setTab('CREATE_EVENT')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'CREATE_EVENT' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            New Event Type
          </button>
          <button
            type="button"
            onClick={() => setTab('SCHEDULE')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'SCHEDULE' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            Weekly Schedule
          </button>
          <button
            type="button"
            onClick={() => setTab('WEBHOOKS')}
            className={`px-3 py-1.5 text-xs font-medium rounded-[7px] cursor-pointer ${
              tab === 'WEBHOOKS' ? 'bg-[#212121] text-white' : 'text-[#575757]'
            }`}
          >
            Webhooks
          </button>
        </div>

        {tab === 'CREATE_EVENT' && (
          <form onSubmit={handleCreateEventType} className="space-y-3.5">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs text-[#575757] mb-1">Event Title</label>
                <input
                  type="text"
                  required
                  value={title}
                  onChange={(e) => {
                    setTitle(e.target.value);
                    if (!slug) {
                      setSlug(
                        e.target.value
                          .toLowerCase()
                          .replace(/[^a-z0-9]+/g, '-')
                          .replace(/^-|-$/g, '')
                      );
                    }
                  }}
                  placeholder="Executive Onboarding"
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">URL Slug</label>
                <input
                  type="text"
                  required
                  value={slug}
                  onChange={(e) => setSlug(e.target.value)}
                  placeholder="executive-onboarding"
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm font-mono"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Team Name</label>
                <input
                  type="text"
                  required
                  value={teamName}
                  onChange={(e) => setTeamName(e.target.value)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Duration (minutes)</label>
                <input
                  type="number"
                  min={5}
                  max={480}
                  value={durationMinutes}
                  onChange={(e) => setDurationMinutes(Number(e.target.value))}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm tabular-nums"
                />
              </div>
              <div>
                <label className="block text-xs text-[#575757] mb-1">Commitment Lead (hours)</label>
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
                <label className="block text-xs text-[#575757] mb-1">Expiration Policy</label>
                <select
                  value={policy}
                  onChange={(e) => setPolicy(e.target.value as any)}
                  className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
                >
                  <option value="AUTO_CANCEL_AND_RECOVER">Auto-Cancel &amp; Recover Waitlist</option>
                  <option value="AUTO_CANCEL_NO_RECOVER">Auto-Cancel &amp; Release</option>
                  <option value="NOTIFY_HOST_ONLY">Notify Host Only</option>
                </select>
              </div>
            </div>
            <div>
              <label className="block text-xs text-[#575757] mb-1">Description</label>
              <textarea
                rows={2}
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                className="w-full border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
            </div>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={onClose} className="px-4 py-2 text-sm text-[#575757] cursor-pointer">
                Cancel
              </button>
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark inline-flex items-center gap-1.5">
                <Plus className="w-3.5 h-3.5" />
                <span>{busy ? 'Creating...' : 'Create Event Type'}</span>
              </button>
            </div>
          </form>
        )}

        {tab === 'SCHEDULE' && (
          <form onSubmit={handleSaveSchedule} className="space-y-3">
            <div className="flex items-center justify-between text-xs text-[#575757]">
              <span className="inline-flex items-center gap-1.5 font-medium text-[#212121]">
                <CalendarClock className="w-4 h-4" />
                Editing schedule for: {selectedEventType?.title || 'Select an event type'}
              </span>
              <button
                type="button"
                onClick={() =>
                  setWindows((prev) => [...prev, { dayOfWeek: 1, startTime: '09:00', endTime: '17:00', timezone: 'UTC' }])
                }
                className="inline-flex items-center gap-1 text-xs font-medium text-[#212121] hover:underline cursor-pointer"
              >
                <Plus className="w-3.5 h-3.5" />
                Add window
              </button>
            </div>

            {loadingSchedule ? (
              <div className="h-24 bg-[#f7f7f7] rounded-[10px] animate-pulse" />
            ) : (
              <div className="space-y-2 max-h-64 overflow-y-auto">
                {windows.map((w, idx) => (
                  <div key={idx} className="flex flex-wrap items-center gap-2 bg-[#f7f7f7] p-2.5 rounded-[10px]">
                    <select
                      value={w.dayOfWeek}
                      onChange={(e) =>
                        setWindows((prev) =>
                          prev.map((row, i) => (i === idx ? { ...row, dayOfWeek: Number(e.target.value) } : row))
                        )
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1.5 text-xs"
                    >
                      {DAY_NAMES.map((d, dIdx) => (
                        <option key={dIdx} value={dIdx}>
                          {d}
                        </option>
                      ))}
                    </select>
                    <input
                      type="time"
                      value={w.startTime}
                      onChange={(e) =>
                        setWindows((prev) => prev.map((row, i) => (i === idx ? { ...row, startTime: e.target.value } : row)))
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1 text-xs tabular-nums"
                    />
                    <span className="text-xs text-[#6b6b6b]">to</span>
                    <input
                      type="time"
                      value={w.endTime}
                      onChange={(e) =>
                        setWindows((prev) => prev.map((row, i) => (i === idx ? { ...row, endTime: e.target.value } : row)))
                      }
                      className="bg-white border border-[#dbdbdb] rounded-[8px] px-2.5 py-1 text-xs tabular-nums"
                    />
                    <button
                      type="button"
                      onClick={() => setWindows((prev) => prev.filter((_, i) => i !== idx))}
                      className="ml-auto p-1 text-[#dc2626] hover:bg-white rounded cursor-pointer"
                      aria-label="Remove availability window"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </div>
                ))}
              </div>
            )}

            <div className="flex justify-end gap-2 pt-2">
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark">
                {busy ? 'Saving...' : 'Save Weekly Schedule'}
              </button>
            </div>
          </form>
        )}

        {tab === 'WEBHOOKS' && (
          <div className="space-y-3">
            <form onSubmit={handleCreateWebhook} className="flex flex-wrap gap-2">
              <input
                type="url"
                required
                value={webhookUrl}
                onChange={(e) => setWebhookUrl(e.target.value)}
                placeholder="https://hooks.example.com/kal-events"
                className="flex-1 min-w-[220px] border border-[#dbdbdb] rounded-[10px] px-3 py-2 text-sm"
              />
              <button type="submit" disabled={busy} className="btn-kal btn-kal-sm btn-kal-dark inline-flex items-center gap-1.5">
                <Webhook className="w-3.5 h-3.5" />
                <span>Add Webhook</span>
              </button>
            </form>

            {webhooks.length === 0 ? (
              <div className="text-xs text-[#6b6b6b] py-4 text-center bg-[#f7f7f7] rounded-[10px]">
                No webhook subscriptions registered yet.
              </div>
            ) : (
              <div className="space-y-2">
                {webhooks.map((wh) => (
                  <div key={wh.id} className="flex items-center justify-between bg-[#f7f7f7] rounded-[10px] px-3.5 py-2.5 text-xs">
                    <div className="truncate pr-3">
                      <div className="font-mono text-[#212121] truncate">{wh.subscriber_url}</div>
                      <div className="text-[#6b6b6b]">{JSON.parse(wh.event_triggers_json).join(', ')}</div>
                    </div>
                    <button
                      type="button"
                      onClick={() => handleDeleteWebhook(wh.id)}
                      className="text-[#dc2626] hover:underline cursor-pointer"
                    >
                      Delete
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

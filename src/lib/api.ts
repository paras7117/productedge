export interface EventType {
  id: string;
  owner_id: string;
  slug: string;
  title: string;
  description: string;
  duration_minutes: number;
  team_name: string;
  team_url: string;
  member_count: number;
  commitment_lead_hours: number;
  reminder_lead_hours: number;
  non_response_policy: 'AUTO_CANCEL_AND_RECOVER' | 'AUTO_CANCEL_NO_RECOVER' | 'NOTIFY_HOST_ONLY';
  waitlist_accept_minutes: number;
  waitlist_priority_mode: 'FIFO' | 'PRIORITY_FIRST';
  host_name?: string;
  host_email?: string;
}

export interface SlotAvailability {
  startTime: string;
  endTime: string;
  status: 'AVAILABLE' | 'BOOKED' | 'RECOVERY_HOLD';
  bookingId?: string;
  waitlistCount: number;
}

export interface BookingWithCommitment {
  id: string;
  event_type_id: string;
  host_id: string;
  attendee_id: string | null;
  attendee_name: string;
  attendee_email: string;
  host_name?: string;
  host_email?: string;
  team_name?: string;
  team_url?: string;
  event_slug?: string;
  duration_minutes?: number;
  title: string;
  notes: string;
  start_time: string;
  end_time: string;
  timezone: string;
  status: string;
  commitment_status: string;
  commitment_deadline: string;
  calendar_sync_status: string;
  commitment_id?: string;
  host_status?: string;
  attendee_status?: string;
  commitment_overall_state?: string;
  color_signal?: 'GREEN' | 'YELLOW' | 'RED';
  commitment_deadline_at?: string;
  non_response_policy?: string;
  host_responded_at?: string | null;
  attendee_responded_at?: string | null;
  waitlist_count?: number;
  created_at: string;
}

export interface WaitlistEntry {
  id: string;
  event_type_id: string;
  slot_start: string;
  slot_end: string;
  email: string;
  name: string;
  priority_score: number;
  priority_tier: 'STANDARD' | 'VIP' | 'URGENT';
  position: number;
  status: 'WAITING' | 'INVITED' | 'ACCEPTED' | 'DECLINED' | 'EXPIRED' | 'LEFT';
  invited_at: string | null;
  invitation_expires_at: string | null;
  team_name?: string;
  event_title?: string;
}

export interface InsightsData {
  eventsCreated: number;
  eventsCommitted: number;
  awaitingCommitment: number;
  rescheduledOrCancelled: number;
  slotsRecovered: number;
  summariesGenerated: number;
  commitmentRate: number;
  series: Array<{ day: string; count: number }>;
}

export interface NotificationItem {
  id: string;
  recipient_email: string;
  booking_id: string | null;
  type: string;
  title: string;
  message: string;
  is_read: number;
  created_at: string;
}

export interface MeetingIntelligenceBundle {
  transcripts: Array<{
    id: string;
    source_type: 'TRANSCRIPT' | 'NOTES';
    content: string;
    author_email: string;
    created_at: string;
  }>;
  summaries: Array<{
    id: string;
    overview: string;
    discussion_points_json: string;
    decisions_json: string;
    follow_up_recommendations_json: string;
    suggested_followup_booking_json: string | null;
    model_used: string;
    agent_run_id: string;
    grounding_source: string;
    created_at: string;
  }>;
  actionItems: Array<{
    id: string;
    description: string;
    responsible_person: string;
    deadline: string | null;
    priority: 'LOW' | 'MEDIUM' | 'HIGH';
    status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED';
  }>;
  agentLogs: Array<{
    id: string;
    agent_name: string;
    event_type: string;
    status: string;
    result_summary: string;
    duration_ms: number;
    created_at: string;
  }>;
}

export interface FetchAgentInfo {
  name: string;
  address: string;
  role: string;
}

export interface HealthStatus {
  status: string;
  agentServiceOnline: boolean;
  agents: FetchAgentInfo[];
  timestamp: string;
}

export interface AllMeetingSummaryItem {
  id: string;
  booking_id: string;
  transcript_id: string;
  overview: string;
  discussion_points_json: string;
  decisions_json: string;
  follow_up_recommendations_json: string;
  suggested_followup_booking_json: string | null;
  model_used: string;
  agent_run_id: string;
  grounding_source: string;
  created_at: string;
  booking_title: string;
  start_time: string;
  end_time: string;
  booking_status: string;
  attendee_name: string;
  attendee_email: string;
  event_type_id: string;
  host_name: string;
  host_email: string;
  team_name: string;
  event_slug: string;
}

export interface AllMeetingSummariesResponse {
  summaries: AllMeetingSummaryItem[];
  actionItemsBySummary: Record<
    string,
    Array<{
      id: string;
      booking_id: string;
      summary_id: string;
      description: string;
      responsible_person: string;
      deadline: string | null;
      priority: 'LOW' | 'MEDIUM' | 'HIGH';
      status: 'PENDING' | 'IN_PROGRESS' | 'COMPLETED';
    }>
  >;
}

export const API_BASE_URL = (import.meta.env.VITE_API_URL || '').replace(/\/+$/, '');

export function apiUrl(path: string): string {
  if (/^https?:\/\//i.test(path)) return path;
  const normalized = path.startsWith('/') ? path : `/${path}`;
  return `${API_BASE_URL}${normalized}`;
}

let inMemoryIdToken: string | null = null;

export function setAuthToken(token: string | null): void {
  inMemoryIdToken = token;
}

export async function apiRequest<T>(
  path: string,
  options: RequestInit & { actionToken?: string | null; actionTokens?: string[] } = {}
): Promise<T> {
  const headers = new Headers(options.headers || {});
  if (!headers.has('Content-Type') && options.body) {
    headers.set('Content-Type', 'application/json');
  }
  if (inMemoryIdToken) {
    headers.set('Authorization', `Bearer ${inMemoryIdToken}`);
  }
  if (options.actionToken) {
    headers.set('X-Action-Token', options.actionToken);
  }
  if (options.actionTokens && options.actionTokens.length > 0) {
    headers.set('X-Action-Tokens', options.actionTokens.join(','));
  }

  const res = await fetch(apiUrl(path), {
    ...options,
    headers,
  });

  const rawText = await res.text();
  let data: unknown = {};
  if (rawText) {
    try {
      data = JSON.parse(rawText);
    } catch {
      if (res.ok) {
        throw new Error(`Unexpected non-JSON response from API (${res.status})`);
      }
      data = {};
    }
  }

  if (!res.ok) {
    const errMsg =
      data && typeof data === 'object' && 'error' in data && typeof (data as { error?: unknown }).error === 'string'
        ? (data as { error: string }).error
        : `Request failed (${res.status})`;
    throw new Error(errMsg);
  }
  return data as T;
}

export async function downloadBookingIcs(bookingId: string, actionToken?: string | null): Promise<void> {
  const headers = new Headers();
  if (inMemoryIdToken) {
    headers.set('Authorization', `Bearer ${inMemoryIdToken}`);
  }
  if (actionToken) {
    headers.set('X-Action-Token', actionToken);
  }
  const res = await fetch(apiUrl(`/api/bookings/${encodeURIComponent(bookingId)}/ics`), { headers });
  if (!res.ok) {
    const data = await res.json().catch(() => ({}));
    throw new Error((data as { error?: string }).error || `Failed to export calendar file (${res.status})`);
  }
  const blob = await res.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `kal-${bookingId}.ics`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}


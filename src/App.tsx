import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { onAuthStateChanged, signInWithPopup, signOut, type User } from 'firebase/auth';
import {
  Battery,
  Bell,
  Check,
  ChevronDown,
  Copy,
  Layers,
  Megaphone,
  Menu,
  Rocket,
  Search,
  Settings,
  Wifi,
  X,
} from 'lucide-react';
import {
  auth,
  googleAuthProvider,
  syncUserProfileToFirestore,
  testFirestoreConnection,
} from './lib/firebase.ts';
import {
  API_BASE_URL,
  apiRequest,
  apiUrl,
  setAuthToken,
  type AllMeetingSummariesResponse,
  type BookingWithCommitment,
  type EventType,
  type HealthStatus,
  type InsightsData,
  type NotificationItem,
  type WaitlistEntry,
} from './lib/api.ts';
import { LiveDemoShowcase } from './components/LiveDemoShowcase.tsx';
import { BookingScheduler } from './components/BookingScheduler.tsx';
import { BookingsCommitmentPanel } from './components/BookingsCommitmentPanel.tsx';
import { WaitlistPanel } from './components/WaitlistPanel.tsx';
import { IntelligenceDrawer } from './components/IntelligenceDrawer.tsx';
import { HostConsoleModal } from './components/HostConsoleModal.tsx';
import { MeetingSummariesSection } from './components/MeetingSummariesSection.tsx';

function getTeamIcon(slug: string) {
  if (slug === 'marketing') return <Megaphone className="w-[17px] h-[17px]" />;
  if (slug === 'sales') return <Rocket className="w-[17px] h-[17px]" />;
  if (slug === 'engineering') return <Settings className="w-[17px] h-[17px]" />;
  return <Layers className="w-[17px] h-[17px]" />;
}

function GoogleLogoSvg() {
  return (
    <svg viewBox="0 0 24 24" className="w-[18px] h-[18px] shrink-0" aria-hidden="true">
      <path
        fill="#4285F4"
        d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"
      />
      <path
        fill="#34A853"
        d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"
      />
      <path
        fill="#FBBC05"
        d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z"
      />
      <path
        fill="#EA4335"
        d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"
      />
    </svg>
  );
}

function DemoQuadLogoSvg() {
  return (
    <svg viewBox="0 0 24 24" className="w-[17px] h-[17px] shrink-0" aria-hidden="true">
      <rect x="2" y="2" width="9" height="9" rx="1.5" fill="#F25022" />
      <rect x="13" y="2" width="9" height="9" rx="1.5" fill="#7FBA00" />
      <rect x="2" y="13" width="9" height="9" rx="1.5" fill="#00A4EF" />
      <rect x="13" y="13" width="9" height="9" rx="1.5" fill="#FFB900" />
    </svg>
  );
}

function SwirlMarkSvg({ className = 'w-4 h-4' }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" className={className} aria-hidden="true">
      <path d="M12 3a4.5 4.5 0 0 1 3.89 6.75L12 16.5l-3.89-6.75A4.5 4.5 0 0 1 12 3Z" />
      <path d="M5.2 9.5a4.5 4.5 0 0 1 6.15-1.65L18 11.7l-3.85 6.65a4.5 4.5 0 0 1-6.15 1.65" />
      <circle cx="12" cy="12" r="2.2" />
    </svg>
  );
}

export default function App() {
  const [fbUser, setFbUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);

  const [eventTypes, setEventTypes] = useState<EventType[]>([]);
  const [selectedEventType, setSelectedEventType] = useState<EventType | null>(null);
  const [insights, setInsights] = useState<InsightsData | null>(null);
  const [bookings, setBookings] = useState<BookingWithCommitment[]>([]);
  const [sessionBookings, setSessionBookings] = useState<BookingWithCommitment[]>([]);
  const [loadingBookings, setLoadingBookings] = useState(false);
  const [waitlistEntries, setWaitlistEntries] = useState<WaitlistEntry[]>([]);
  const [notifications, setNotifications] = useState<NotificationItem[]>([]);
  const [showNotifPopover, setShowNotifPopover] = useState(false);

  const [actorTokens, setActorTokens] = useState<
    Record<string, { hostActionToken?: string; attendeeActionToken?: string }>
  >({});
  const [waitlistTokens, setWaitlistTokens] = useState<Record<string, string>>({});

  const [refreshSignal, setRefreshSignal] = useState(0);
  const [demoRunTrigger, setDemoRunTrigger] = useState(0);
  const [copiedOpenApi, setCopiedOpenApi] = useState(false);
  const [health, setHealth] = useState<HealthStatus | null>(null);
  const [summariesData, setSummariesData] = useState<AllMeetingSummariesResponse>({
    summaries: [],
    actionItemsBySummary: {},
  });
  const [loadingSummaries, setLoadingSummaries] = useState(false);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [hostConsoleOpen, setHostConsoleOpen] = useState(false);
  const [intelligenceOpen, setIntelligenceOpen] = useState(false);
  const [intelligenceBooking, setIntelligenceBooking] = useState<BookingWithCommitment | null>(null);
  const [prefillFollowUpTitle, setPrefillFollowUpTitle] = useState<string | undefined>(undefined);
  const [toast, setToast] = useState<{ kind: 'success' | 'error'; text: string } | null>(null);

  const notify = useCallback((kind: 'success' | 'error', text: string) => {
    setToast({ kind, text });
    setTimeout(() => {
      setToast((prev) => (prev?.text === text ? null : prev));
    }, 5000);
  }, []);

  // 1. Validate Firestore connection on boot + listen to Firebase Auth
  useEffect(() => {
    testFirestoreConnection();
    const unsub = onAuthStateChanged(auth, async (user) => {
      setFbUser(user);
      if (user) {
        try {
          const token = await user.getIdToken();
          setAuthToken(token);
          await syncUserProfileToFirestore(user.uid, user.displayName || '', user.email || '');
        } catch {
          // Non-fatal if user cancelled or offline
        }
      } else {
        setAuthToken(null);
      }
      setAuthReady(true);
    });
    return () => unsub();
  }, []);

  const loadCoreData = useCallback(async () => {
    try {
      const [etRes, insRes] = await Promise.all([
        apiRequest<{ eventTypes?: EventType[] }>('/api/event-types'),
        apiRequest<InsightsData>('/api/insights'),
      ]);
      const list = Array.isArray(etRes?.eventTypes) ? etRes.eventTypes : [];
      setEventTypes(list);
      if (insRes && typeof insRes === 'object') {
        setInsights({
          eventsCreated: Number(insRes.eventsCreated ?? 0),
          eventsCommitted: Number(insRes.eventsCommitted ?? 0),
          awaitingCommitment: Number(insRes.awaitingCommitment ?? 0),
          rescheduledOrCancelled: Number(insRes.rescheduledOrCancelled ?? 0),
          slotsRecovered: Number(insRes.slotsRecovered ?? 0),
          summariesGenerated: Number(insRes.summariesGenerated ?? 0),
          commitmentRate: Number(insRes.commitmentRate ?? 0),
          series: Array.isArray(insRes.series) ? insRes.series : [],
        });
      }
      const teamParam = new URLSearchParams(window.location.search).get('team');
      setSelectedEventType((prev) => {
        if (prev) {
          return list.find((e) => e.id === prev.id) || list[0] || null;
        }
        if (teamParam) {
          const matched = list.find((e) => e.slug === teamParam || e.id === teamParam);
          if (matched) return matched;
        }
        return list[0] || null;
      });
    } catch (err) {
      notify('error', err instanceof Error ? err.message : 'Failed to load catalog');
    }
  }, [notify]);

  const loadBookingsAndNotifs = useCallback(async () => {
    if (!fbUser) {
      setBookings([]);
      setNotifications([]);
      return;
    }
    setLoadingBookings(true);
    try {
      const token = await fbUser.getIdToken();
      setAuthToken(token);
      const [bRes, nRes] = await Promise.all([
        apiRequest<{ bookings?: BookingWithCommitment[] }>('/api/bookings'),
        apiRequest<{ notifications?: NotificationItem[] }>('/api/notifications'),
      ]);
      setBookings(Array.isArray(bRes?.bookings) ? bRes.bookings : []);
      setNotifications(Array.isArray(nRes?.notifications) ? nRes.notifications : []);
    } catch {
      // Keep UI responsive
    } finally {
      setLoadingBookings(false);
    }
  }, [fbUser]);

  const loadWaitlist = useCallback(async () => {
    if (!selectedEventType) return;
    try {
      const res = await apiRequest<{ entries?: WaitlistEntry[] }>(
        `/api/waitlist?eventTypeId=${encodeURIComponent(selectedEventType.id)}`
      );
      setWaitlistEntries(Array.isArray(res?.entries) ? res.entries : []);
    } catch {
      // ignore
    }
  }, [selectedEventType?.id]);

  // Refresh session bookings that aren't already in authenticated list
  const refreshSessionBookings = useCallback(async () => {
    if (sessionBookings.length === 0) return;
    const updated: BookingWithCommitment[] = [];
    for (const sb of sessionBookings) {
      const tok = actorTokens[sb.id]?.attendeeActionToken || actorTokens[sb.id]?.hostActionToken;
      if (!tok) {
        updated.push(sb);
        continue;
      }
      try {
        const detail = await apiRequest<any>(`/api/bookings/${sb.id}`, { actionToken: tok });
        updated.push({
          ...detail.booking,
          commitment_id: detail.commitment?.id,
          host_status: detail.commitment?.host_status,
          attendee_status: detail.commitment?.attendee_status,
          commitment_overall_state: detail.commitment?.overall_state,
          color_signal: detail.commitment?.color_signal,
          commitment_deadline_at: detail.commitment?.deadline_at,
        });
      } catch {
        updated.push(sb);
      }
    }
    setSessionBookings(updated);
  }, [sessionBookings.length, actorTokens]);

  const loadSummariesAndHealth = useCallback(async () => {
    setLoadingSummaries(true);
    try {
      if (fbUser) {
        const token = await fbUser.getIdToken();
        setAuthToken(token);
      }
      const tokenList = Object.values(actorTokens)
        .flatMap((t) => [t.attendeeActionToken, t.hostActionToken])
        .filter((t): t is string => Boolean(t));

      const [healthRes, sumRes] = await Promise.all([
        apiRequest<HealthStatus>('/api/health').catch(() => null),
        apiRequest<AllMeetingSummariesResponse>('/api/intelligence/summaries', {
          actionTokens: tokenList,
        }).catch((): AllMeetingSummariesResponse => ({ summaries: [], actionItemsBySummary: {} })),
      ]);
      if (healthRes) setHealth(healthRes);
      setSummariesData({
        summaries: Array.isArray(sumRes?.summaries) ? sumRes.summaries : [],
        actionItemsBySummary:
          sumRes?.actionItemsBySummary &&
          typeof sumRes.actionItemsBySummary === 'object' &&
          !Array.isArray(sumRes.actionItemsBySummary)
            ? (sumRes.actionItemsBySummary as AllMeetingSummariesResponse['actionItemsBySummary'])
            : {},
      });
    } finally {
      setLoadingSummaries(false);
    }
  }, [fbUser, actorTokens]);

  const triggerGlobalRefresh = useCallback(() => {
    setRefreshSignal((s) => s + 1);
    void loadCoreData();
    void loadBookingsAndNotifs();
    void loadWaitlist();
    void refreshSessionBookings();
    void loadSummariesAndHealth();
  }, [loadCoreData, loadBookingsAndNotifs, loadWaitlist, refreshSessionBookings, loadSummariesAndHealth]);

  useEffect(() => {
    void loadCoreData();
  }, [loadCoreData]);

  useEffect(() => {
    if (authReady) {
      void loadBookingsAndNotifs();
      void loadSummariesAndHealth();
    }
  }, [authReady, loadBookingsAndNotifs, loadSummariesAndHealth]);

  useEffect(() => {
    void loadWaitlist();
  }, [loadWaitlist, refreshSignal]);

  // Real-time WebSocket subscription on port 3000 (/ws) or configured API_BASE_URL
  useEffect(() => {
    const wsUrl = API_BASE_URL
      ? `${API_BASE_URL.replace(/^http/i, 'ws')}/ws`
      : `${window.location.protocol === 'https:' ? 'wss:' : 'ws:'}//${window.location.host}/ws`;
    let socket: WebSocket | null = null;
    let reconnectTimer: ReturnType<typeof setTimeout> | null = null;
    let closed = false;

    const connect = () => {
      if (closed) return;
      socket = new WebSocket(wsUrl);
      socket.onmessage = (evt) => {
        try {
          const msg = JSON.parse(evt.data);
          if (msg.type && msg.type !== 'ws:connected') {
            triggerGlobalRefresh();
          }
        } catch {
          // ignore
        }
      };
      socket.onclose = () => {
        if (!closed) {
          reconnectTimer = setTimeout(connect, 3000);
        }
      };
    };

    connect();
    return () => {
      closed = true;
      if (reconnectTimer) clearTimeout(reconnectTimer);
      socket?.close();
    };
  }, [triggerGlobalRefresh]);

  const mergedBookings = useMemo(() => {
    const map = new Map<string, BookingWithCommitment>();
    for (const b of bookings) {
      map.set(b.id, b);
    }
    for (const sb of sessionBookings) {
      if (!map.has(sb.id)) {
        map.set(sb.id, sb);
      }
    }
    return Array.from(map.values()).sort((a, b) => b.created_at.localeCompare(a.created_at));
  }, [bookings, sessionBookings]);

  const handleSignIn = async () => {
    try {
      await signInWithPopup(auth, googleAuthProvider);
      notify('success', 'Signed in with Google.');
    } catch (err) {
      notify('error', err instanceof Error ? err.message : 'Sign-in cancelled or failed');
    }
  };

  const handleSignOut = async () => {
    await signOut(auth);
    setAuthToken(null);
    setBookings([]);
    setNotifications([]);
    notify('success', 'Signed out.');
  };

  const handleBookingCreated = useCallback(
    (payload: {
      booking: any;
      commitment: any;
      hostActionToken: string;
      attendeeActionToken: string;
    }) => {
      setActorTokens((prev) => ({
        ...prev,
        [payload.booking.id]: {
          hostActionToken: payload.hostActionToken,
          attendeeActionToken: payload.attendeeActionToken,
        },
      }));

      const combined: BookingWithCommitment = {
        ...payload.booking,
        commitment_id: payload.commitment.id,
        host_status: payload.commitment.host_status,
        attendee_status: payload.commitment.attendee_status,
        commitment_overall_state: payload.commitment.overall_state,
        color_signal: payload.commitment.color_signal,
        commitment_deadline_at: payload.commitment.deadline_at,
      };

      setSessionBookings((prev) => [combined, ...prev.filter((x) => x.id !== combined.id)]);
      triggerGlobalRefresh();
    },
    [triggerGlobalRefresh]
  );

  const handleMarkNotifRead = async (id: string) => {
    try {
      await apiRequest(`/api/notifications/${id}/read`, { method: 'PATCH' });
      setNotifications((prev) => prev.map((n) => (n.id === id ? { ...n, is_read: 1 } : n)));
    } catch {
      // ignore
    }
  };

  const scrollToSection = (id: string) => {
    setMobileMenuOpen(false);
    document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' });
  };

  const launchDemo = () => {
    setMobileMenuOpen(false);
    scrollToSection('demo-showcase');
    setDemoRunTrigger((c) => c + 1);
  };

  const handleCopyOpenApi = async () => {
    const specUrl = `${window.location.origin}${apiUrl('/api/openapi.json')}`;
    try {
      await navigator.clipboard.writeText(specUrl);
      setCopiedOpenApi(true);
      notify('success', 'Copied OpenAPI JSON URL to clipboard.');
      setTimeout(() => setCopiedOpenApi(false), 2000);
    } catch {
      window.open(apiUrl('/api/docs'), '_blank', 'noopener,noreferrer');
    }
  };

  const summarizedBookingIds = useMemo(
    () => new Set((Array.isArray(summariesData?.summaries) ? summariesData.summaries : []).map((s) => s.booking_id)),
    [summariesData?.summaries]
  );

  // Build SVG path and point coordinates from real insights series
  const chartPaths = useMemo(() => {
    const pts = insights?.series || [];
    if (pts.length === 0) {
      return {
        line: 'M0,105 L400,105',
        fill: 'M0,105 L400,105 L400,120 L0,120 Z',
        points: [] as Array<{ x: number; y: number; day: string; count: number }>,
      };
    }
    if (pts.length === 1) {
      const y = Math.max(20, 105 - Math.min(80, pts[0].count * 12));
      return {
        line: `M0,${y} L400,${y}`,
        fill: `M0,${y} L400,${y} L400,120 L0,120 Z`,
        points: [{ x: 200, y, day: pts[0].day, count: pts[0].count }],
      };
    }
    const maxCount = Math.max(1, ...pts.map((p) => p.count));
    const points = pts.map((p, idx) => {
      const x = Math.round((idx / (pts.length - 1)) * 400);
      const y = Math.round(105 - (p.count / maxCount) * 80);
      return { x, y, day: p.day, count: p.count };
    });
    const line = `M${points.map((p) => `${p.x},${p.y}`).join(' L')}`;
    const fill = `${line} L400,120 L0,120 Z`;
    return { line, fill, points };
  }, [insights]);

  const unreadCount = notifications.filter((n) => !n.is_read).length;
  const nextUpcoming = mergedBookings.find((b) => b.status !== 'CANCELLED');
  const safariStatusText = nextUpcoming
    ? `${nextUpcoming.title.slice(0, 22)}${nextUpcoming.title.length > 22 ? '…' : ''} · ${nextUpcoming.color_signal || 'PENDING'}`
    : `${selectedEventType?.team_name || 'Marketing'} · ${insights ? `${insights.eventsCreated} bookings` : 'Live'}`;
  const macMenuClock = useMemo(
    () =>
      new Intl.DateTimeFormat('en-US', {
        weekday: 'short',
        day: 'numeric',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false,
      }).format(new Date()),
    [refreshSignal]
  );

  return (
    <div className="min-h-screen bg-white text-[#111111]">
      {/* Top Floating White Pill Navbar (Cal.com v7 Aesthetic) */}
      <header className="nav-shell">
        <nav className="nav-container">
          <a href="/" className="logo">
            Cal.com
          </a>

          <ul className="nav-links">
            <li>
              <button type="button" onClick={() => scrollToSection('scheduler-section')}>
                Schedule <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('bookings-section')}>
                Commitments <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button
                type="button"
                onClick={() => {
                  if (!intelligenceBooking && mergedBookings[0]) {
                    setIntelligenceBooking(mergedBookings[0]);
                  }
                  setIntelligenceOpen(true);
                }}
              >
                AI <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('waitlist-section')}>
                Waitlist <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('summaries-section')}>
                Summaries <ChevronDown className="w-3.5 h-3.5 text-[#71717a]" />
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('demo-showcase')}>
                Demo
              </button>
            </li>
            <li>
              <a href={apiUrl('/api/docs')} target="_blank" rel="noreferrer">
                API Docs
              </a>
            </li>
          </ul>

          <div className="nav-actions relative">
            <div className="avatar-stack hidden sm:flex">
              <div className="avatar av-1" />
              <div className="avatar av-2" />
            </div>

            {fbUser && (
              <div className="relative">
                <button
                  type="button"
                  aria-label="Notifications"
                  onClick={() => setShowNotifPopover((v) => !v)}
                  className="relative p-2 rounded-[10px] hover:bg-[#f4f4f5] text-[#111] cursor-pointer"
                >
                  <Bell className="w-4 h-4" />
                  {unreadCount > 0 && (
                    <span className="absolute -top-0.5 -right-0.5 text-[10px] font-mono font-bold bg-[#111] text-white rounded-full px-1 tabular-nums">
                      {unreadCount}
                    </span>
                  )}
                </button>

                {showNotifPopover && (
                  <div className="absolute right-0 mt-2 w-80 bg-white border border-[#e5e7eb] rounded-[14px] shadow-xl p-3 z-50 space-y-2 max-h-96 overflow-y-auto">
                    <div className="flex items-center justify-between text-xs font-semibold text-[#111] pb-1 border-b border-[#f4f4f5]">
                      <span>Notifications</span>
                      <span className="tabular-nums">{unreadCount} unread</span>
                    </div>
                    {notifications.length === 0 ? (
                      <div className="text-xs text-[#6b7280] py-3 text-center">No notifications yet.</div>
                    ) : (
                      notifications.map((n) => (
                        <div
                          key={n.id}
                          className={`p-2.5 rounded-[10px] text-xs border ${
                            n.is_read ? 'bg-white border-[#f4f4f5] text-[#6b7280]' : 'bg-[#fafafa] border-[#d4d4d8]'
                          }`}
                        >
                          <div className="flex items-start justify-between gap-2">
                            <span className="font-semibold text-[#111]">{n.title}</span>
                            {!n.is_read && (
                              <button
                                type="button"
                                onClick={() => handleMarkNotifRead(n.id)}
                                title="Mark as read"
                                className="text-[#52525b] hover:text-[#111] cursor-pointer"
                              >
                                <Check className="w-3.5 h-3.5" />
                              </button>
                            )}
                          </div>
                          <p className="mt-0.5 leading-snug">{n.message}</p>
                        </div>
                      ))
                    )}
                  </div>
                )}
              </div>
            )}

            <button
              type="button"
              onClick={() => {
                if (!fbUser) {
                  void handleSignIn();
                  return;
                }
                setHostConsoleOpen(true);
              }}
              className="hidden md:inline-flex text-sm font-medium text-[#111] hover:text-[#71717a] cursor-pointer whitespace-nowrap"
            >
              Host Console
            </button>

            {fbUser ? (
              <button
                type="button"
                onClick={handleSignOut}
                className="btn-kal btn-kal-sm btn-kal-dark hidden sm:inline-flex"
              >
                {fbUser.email?.split('@')[0]} · Sign out
              </button>
            ) : (
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="btn-kal btn-kal-sm btn-kal-dark hidden sm:inline-flex"
              >
                Open App
              </button>
            )}

            <button
              type="button"
              aria-label={mobileMenuOpen ? 'Close navigation menu' : 'Open navigation menu'}
              onClick={() => setMobileMenuOpen((v) => !v)}
              className="lg:hidden p-2 rounded-[10px] hover:bg-[#f4f4f5] text-[#111] cursor-pointer"
            >
              {mobileMenuOpen ? <X className="w-4 h-4" /> : <Menu className="w-4 h-4" />}
            </button>
          </div>
        </nav>

        {mobileMenuOpen && (
          <div className="lg:hidden max-w-[1180px] mx-auto mt-2 bg-white border border-[#e5e7eb] rounded-[16px] p-3 shadow-md flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => scrollToSection('scheduler-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Schedule
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('bookings-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Commitments
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('waitlist-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Waitlist
            </button>
            <button
              type="button"
              onClick={() => scrollToSection('summaries-section')}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Summaries
            </button>
            <button
              type="button"
              onClick={launchDemo}
              className="px-3 py-1.5 text-xs font-medium bg-[#111] text-white rounded-[8px] cursor-pointer"
            >
              Run Demo
            </button>
            <button
              type="button"
              onClick={() => {
                setMobileMenuOpen(false);
                if (!fbUser) {
                  void handleSignIn();
                  return;
                }
                setHostConsoleOpen(true);
              }}
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px] cursor-pointer"
            >
              Host Console
            </button>
            <a
              href={apiUrl('/api/docs')}
              target="_blank"
              rel="noreferrer"
              className="px-3 py-1.5 text-xs font-medium bg-[#fafafa] border border-[#e5e7eb] rounded-[8px]"
            >
              API Docs
            </a>
          </div>
        )}
      </header>

      {/* Toast Notification */}
      {toast && (
        <div
          role="status"
          className={`fixed top-20 right-6 z-50 max-w-sm rounded-[14px] px-4 py-3 text-sm shadow-lg border ${
            toast.kind === 'error'
              ? 'bg-white border-[#ef4444] text-[#991b1b]'
              : 'bg-[#111111] border-[#111111] text-white'
          }`}
        >
          {toast.text}
        </div>
      )}

      <main className="pb-14">
        {/* Centered Editorial Hero (Moulded to Cal.com v7 Reference Image) */}
        <section className="hero-v7">
          {/* Interactive Release Announcement Button */}
          <div className="flex justify-center mb-6">
            <button
              type="button"
              onClick={launchDemo}
              className="shimmer-sweep inline-flex items-center gap-2 border border-[#e5e7eb] bg-white hover:border-[#a1a1aa] rounded-[11px] px-2.5 py-1 shadow-[0_1px_2px_rgba(0,0,0,0.04)] text-xs font-medium text-[#111] cursor-pointer transition"
            >
              <span className="bg-[#f4f4f5] border border-[#e5e7eb] rounded-[6px] px-1.5 py-0.5 text-[10px] font-semibold tracking-wider text-[#52525b]">
                NEW
              </span>
              <span>Cal.com launches v7 · Live Commitments &amp; AI Summaries</span>
            </button>
          </div>

          {/* Iconic 2-line Display Title with Inline Visual Tiles */}
          <h1 className="hero-v7-title">
            <span className="inline-flex flex-wrap items-center justify-center gap-x-3 gap-y-2">
              <span>Where</span>
              {/* Editorial Collaboration Tile */}
              <span
                aria-hidden="true"
                className="inline-flex items-center justify-center w-[88px] h-[52px] rounded-[14px] overflow-hidden border border-[#e5e7eb] bg-[#e7e5e4] shadow-[0_2px_8px_rgba(0,0,0,0.06)] align-middle"
              >
                <svg viewBox="0 0 88 52" className="w-full h-full">
                  <rect width="88" height="52" fill="#d6d3d1" />
                  <ellipse cx="44" cy="40" rx="34" ry="16" fill="#f5f5f4" />
                  <circle cx="29" cy="18" r="7.5" fill="#44403c" />
                  <path d="M16 38c1.5-8 7-12 13-12s11.5 4 13 12" fill="#57534e" />
                  <circle cx="58" cy="16" r="7.5" fill="#292524" />
                  <path d="M44 37c1.8-8.5 7.5-12.5 14-12.5s12.2 4 14 12.5" fill="#1c1917" />
                  <rect x="36" y="29" width="16" height="10" rx="2" fill="#a8a29e" />
                </svg>
              </span>
              <span>people</span>
              {/* Floating Interactive Mini Intro Call Card */}
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="shimmer-sweep hidden sm:inline-flex flex-col align-middle text-left ml-1 bg-white border border-[#e5e7eb] hover:border-[#111] rounded-[13px] px-2.5 py-2 shadow-[0_4px_14px_rgba(0,0,0,0.05)] transition cursor-pointer"
              >
                <span className="flex items-center justify-between gap-2.5 text-[11px] font-semibold text-[#111] leading-none">
                  <span>Intro call</span>
                  <span className="bg-[#f4f4f5] text-[#52525b] px-1.5 py-0.5 rounded text-[10px] font-mono tabular-nums">
                    {selectedEventType?.duration_minutes || 30}m
                  </span>
                </span>
                <span className="mt-1.5 inline-flex items-center gap-1.5 border border-[#f1f5f9] rounded-[7px] px-2 py-1 text-[11px] font-mono text-[#111] bg-[#fafafa] leading-none">
                  <SwirlMarkSvg className="w-3 h-3 text-[#27272a]" />
                  <span className="tabular-nums">18:00</span>
                </span>
              </button>
            </span>

            <br className="hidden sm:block" />

            <span className="inline-flex flex-wrap items-center justify-center gap-x-3 gap-y-2 mt-1">
              <span>find</span>
              {/* Analog Clock + CAL Badge Tile */}
              <span
                aria-hidden="true"
                className="inline-flex items-center gap-2 h-[54px] px-3 rounded-[14px] border border-[#e5e7eb] bg-[#fafafa] shadow-[0_2px_8px_rgba(0,0,0,0.04)] align-middle"
              >
                <svg viewBox="0 0 36 36" className="w-8 h-8">
                  <circle cx="18" cy="18" r="16" fill="#ffffff" stroke="#d4d4d8" strokeWidth="1.5" />
                  <circle cx="18" cy="18" r="1.6" fill="#111111" />
                  <line x1="18" y1="18" x2="18" y2="9" stroke="#111111" strokeWidth="1.8" strokeLinecap="round" />
                  <line x1="18" y1="18" x2="25" y2="21" stroke="#52525b" strokeWidth="1.4" strokeLinecap="round" />
                  <line x1="18" y1="4.5" x2="18" y2="6.5" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="18" y1="29.5" x2="18" y2="31.5" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="4.5" y1="18" x2="6.5" y2="18" stroke="#a1a1aa" strokeWidth="1.2" />
                  <line x1="29.5" y1="18" x2="31.5" y2="18" stroke="#a1a1aa" strokeWidth="1.2" />
                </svg>
                <span className="font-mono text-xs font-bold tracking-[0.08em] text-[#27272a]">CAL</span>
              </span>
              <span className="hero-shimmer-text">the time to meet</span>
            </span>
          </h1>

          <p className="mt-5 text-[1.0625rem] md:text-[1.1875rem] text-[#52525b] max-w-[640px] mx-auto leading-relaxed">
            Making time for millions of people every month. Powered by two-sided commitments, automatic waitlist recovery,
            and Fetch.ai meeting intelligence.
          </p>

          {/* Dual Centered CTA Row (Obsidian Google Sign-in + Crisp White Live Demo Runner) */}
          <div className="mt-7 flex flex-wrap items-center justify-center gap-3">
            {fbUser ? (
              <button
                type="button"
                onClick={() => scrollToSection('scheduler-section')}
                className="shimmer-sweep-dark inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-[#1a1a1a] hover:bg-[#2d2d2d] text-white text-[15px] font-semibold shadow-sm transition cursor-pointer whitespace-nowrap"
              >
                <GoogleLogoSvg />
                <span>Schedule as {fbUser.email?.split('@')[0]}</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={handleSignIn}
                className="shimmer-sweep-dark inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-[#1a1a1a] hover:bg-[#2d2d2d] text-white text-[15px] font-semibold shadow-sm transition cursor-pointer whitespace-nowrap"
              >
                <GoogleLogoSvg />
                <span>Sign in with Google</span>
              </button>
            )}

            <button
              type="button"
              onClick={launchDemo}
              className="shimmer-sweep inline-flex items-center justify-center gap-2.5 h-12 px-6 rounded-[12px] bg-white hover:bg-[#fafafa] border border-[#dbdbdb] hover:border-[#a1a1aa] text-[#111111] text-[15px] font-semibold shadow-xs transition cursor-pointer whitespace-nowrap"
            >
              <DemoQuadLogoSvg />
              <span>Launch Commitment Demo</span>
            </button>
          </div>

          {/* Sub-CTA Utility Strip */}
          <div className="mt-4 flex flex-wrap items-center justify-center gap-2 text-xs text-[#52525b]">
            <span>Guest booking enabled. No credit card required.</span>
            <span className="text-[#a1a1aa]">For Agents:</span>
            <button
              type="button"
              onClick={() => void handleCopyOpenApi()}
              className="inline-flex items-center gap-1.5 border border-[#e5e7eb] bg-white hover:border-[#111] rounded-[8px] px-2.5 py-1 font-mono text-[11px] text-[#111] cursor-pointer transition"
            >
              <span>{copiedOpenApi ? 'Copied OpenAPI URL!' : 'Read kal.com/openapi.json'}</span>
              {copiedOpenApi ? <Check className="w-3 h-3 text-[#16a34a]" /> : <Copy className="w-3 h-3 text-[#71717a]" />}
            </button>
          </div>

          {/* 4 Monochrome AI & Protocol Marks */}
          <div className="mt-6 flex items-center justify-center gap-6 text-[#27272a]">
            <button
              type="button"
              title="Fetch.ai Multi-Agent Summaries"
              onClick={() => scrollToSection('summaries-section')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M12 2v20M2 12h20M4.9 4.9l14.2 14.2M19.1 4.9L4.9 19.1" strokeLinecap="round" />
              </svg>
            </button>
            <button
              type="button"
              title="Open Meeting Intelligence Drawer"
              onClick={() => {
                if (!intelligenceBooking && mergedBookings[0]) {
                  setIntelligenceBooking(mergedBookings[0]);
                }
                setIntelligenceOpen(true);
              }}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <SwirlMarkSvg className="w-[18px] h-[18px]" />
            </button>
            <button
              type="button"
              title="Two-Sided Commitment Engine"
              onClick={() => scrollToSection('bookings-section')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <circle cx="12" cy="12" r="8" />
                <path d="M5 19L19 5" strokeLinecap="round" />
              </svg>
            </button>
            <button
              type="button"
              title="Interactive API Docs"
              onClick={() => window.open(apiUrl('/api/docs'), '_blank', 'noopener,noreferrer')}
              className="p-1.5 hover:text-[#71717a] transition cursor-pointer"
            >
              <svg viewBox="0 0 24 24" className="w-[18px] h-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M12 3l3 4 5-1-2 5 4 3-5 2 1 5-6-3-6 3 1-5-5-2 4-3-2-5 5 1 3-4Z" strokeLinejoin="round" />
              </svg>
            </button>
          </div>
        </section>

        {/* macOS Safari Showcase Window (Matches Reference Image + Live Interactive Demo + Live DB Cards) */}
        <section id="demo-showcase" className="safari-showcase-wrap">
          <div className="safari-frame">
            {/* macOS Top System Menu Bar */}
            <div className="flex flex-wrap items-center justify-between gap-2 px-4 py-2 bg-white/85 border-b border-[#e5e7eb] text-[12px] text-[#111]">
              <div className="flex items-center gap-4">
                <span className="font-bold tracking-tight"></span>
                <span className="font-semibold">Safari</span>
                <span className="hidden sm:inline text-[#52525b]">File</span>
                <span className="hidden sm:inline text-[#52525b]">Edit</span>
                <span className="hidden sm:inline text-[#52525b]">View</span>
                <span className="hidden md:inline text-[#52525b]">Window</span>
                <span className="hidden md:inline text-[#52525b]">Help</span>
              </div>
              <div className="flex items-center gap-3 text-[11px] text-[#3f3f46]">
                <span className="font-display font-semibold text-[#111]">Cal</span>
                <span className="hidden sm:inline truncate max-w-[230px]">{safariStatusText}</span>
                <Battery className="w-3.5 h-3.5 text-[#52525b] hidden sm:inline" />
                <Wifi className="w-3.5 h-3.5 text-[#52525b] hidden sm:inline" />
                <Search className="w-3 h-3 text-[#52525b] hidden sm:inline" />
                <span className="font-mono tabular-nums">{macMenuClock}</span>
              </div>
            </div>

            {/* Safari Address Toolbar */}
            <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5 bg-[#fafafa] border-b border-[#e5e7eb]">
              <div className="flex items-center gap-1.5">
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#e4e4e7]" />
              </div>
              <div className="flex-1 max-w-md mx-auto bg-white border border-[#e5e7eb] rounded-[8px] px-3 py-1 text-center font-mono text-[11px] text-[#52525b] truncate">
                {selectedEventType?.team_url || 'team.kal.com/marketing'}
              </div>
              <div className="flex items-center gap-2">
                <a
                  href={apiUrl('/api/docs')}
                  target="_blank"
                  rel="noreferrer"
                  className="text-[11px] font-medium text-[#52525b] hover:text-[#111] whitespace-nowrap"
                >
                  OpenAPI
                </a>
              </div>
            </div>

            {/* Live Viewport Inside Safari Window */}
            <div className="p-4 sm:p-6 bg-[#f4f4f5]">
              {/* Interactive 4-Step End-to-End Backend Demo */}
              <LiveDemoShowcase
                eventTypes={eventTypes}
                selectedEventType={selectedEventType}
                runTrigger={demoRunTrigger}
                onBookingCreated={handleBookingCreated}
                onWaitlistTokenIssued={(entryId, token) =>
                  setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
                }
                onRefresh={triggerGlobalRefresh}
                onJumpToSummaries={() => scrollToSection('summaries-section')}
                onOpenIntelligence={(booking) => {
                  setIntelligenceBooking(booking);
                  setIntelligenceOpen(true);
                }}
                onNotify={notify}
              />

              {/* Live 2-Card Team Routing & Workspace Insights Grid */}
              <div className="preview-grid">
                <div className="kal-card">
                  <div className="flex items-center justify-between mb-3">
                    <h2 className="font-display text-base font-semibold text-[#111]">Team Routing Groups</h2>
                    <span className="text-xs text-[#71717a] tabular-nums">{eventTypes.length} active</span>
                  </div>
                  <div className="routing-list">
                    {eventTypes.map((et) => {
                      const isActive = selectedEventType?.id === et.id;
                      return (
                        <button
                          key={et.id}
                          type="button"
                          onClick={() => {
                            setSelectedEventType(et);
                            scrollToSection('scheduler-section');
                          }}
                          className={`routing-item ${isActive ? 'active' : ''}`}
                        >
                          <div className="routing-icon">{getTeamIcon(et.slug)}</div>
                          <div className="routing-info">
                            <span className="routing-name">{et.team_name}</span>
                            <span className="routing-url">{et.team_url}</span>
                          </div>
                          <span className="routing-count tabular-nums">{et.member_count} members</span>
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="kal-card">
                  <div className="insights-header">
                    <h2 className="insights-title">Insights</h2>
                    <span className="insights-period">Live SQLite + Fetch.ai</span>
                  </div>

                  <div className="metrics-grid">
                    <div className="metric-card">
                      <span className="metric-label">Events created</span>
                      <span className="metric-value">{insights ? insights.eventsCreated : 0}</span>
                      <span className="metric-change tabular-nums">
                        {insights ? `${insights.awaitingCommitment} awaiting` : '0 awaiting'}
                      </span>
                    </div>
                    <div className="metric-card">
                      <span className="metric-label">Events committed</span>
                      <span className="metric-value">{insights ? insights.eventsCommitted : 0}</span>
                      <span className="metric-change text-[#16a34a] tabular-nums">
                        {insights ? `${insights.commitmentRate}% green rate` : '0% green rate'}
                      </span>
                    </div>
                    <div className="metric-card">
                      <span className="metric-label">Slots recovered</span>
                      <span className="metric-value">{insights ? insights.slotsRecovered : 0}</span>
                      <span className="metric-change tabular-nums">
                        {insights ? `${insights.rescheduledOrCancelled} cancelled` : '0 cancelled'}
                      </span>
                    </div>
                  </div>

                  <div className="chart-area flex flex-col justify-between p-3">
                    <svg className="w-full h-24 block" viewBox="0 0 400 120" preserveAspectRatio="none">
                      <defs>
                        <linearGradient id="chartGrad" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="#111111" stopOpacity="0.14" />
                          <stop offset="100%" stopColor="#111111" stopOpacity="0" />
                        </linearGradient>
                      </defs>
                      <path d={chartPaths.fill} fill="url(#chartGrad)" />
                      <path d={chartPaths.line} fill="none" stroke="#111111" strokeWidth="2.5" strokeLinecap="round" />
                      {chartPaths.points.map((pt) => (
                        <circle key={pt.day} cx={pt.x} cy={pt.y} r="3.5" fill="#111111" />
                      ))}
                    </svg>
                    <div className="flex items-center justify-between text-[11px] text-[#71717a] font-mono tabular-nums pt-1 border-t border-[#f4f4f5]">
                      <span>
                        {insights?.series?.length
                          ? `${insights.series[0].day} → ${insights.series[insights.series.length - 1].day}`
                          : 'Booking activity'}
                      </span>
                      <span>{insights ? `${insights.summariesGenerated} AI summaries generated` : '0 AI summaries'}</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Functional Scheduler + Policy Config */}
        <BookingScheduler
          eventTypes={eventTypes}
          selectedEventType={selectedEventType}
          onSelectEventType={setSelectedEventType}
          userEmail={fbUser?.email || null}
          userName={fbUser?.displayName || null}
          isSignedIn={Boolean(fbUser)}
          refreshSignal={refreshSignal}
          prefillTitle={prefillFollowUpTitle}
          onBookingCreated={handleBookingCreated}
          onWaitlistJoined={() => triggerGlobalRefresh()}
          onEventTypeUpdated={triggerGlobalRefresh}
          onNotify={notify}
        />

        {/* Two-Sided Commitment Engine & Bookings */}
        <BookingsCommitmentPanel
          bookings={mergedBookings}
          loading={loadingBookings}
          actorTokens={actorTokens}
          summarizedBookingIds={summarizedBookingIds}
          userEmail={fbUser?.email || null}
          onRefresh={triggerGlobalRefresh}
          onWaitlistTokenIssued={(entryId, token) =>
            setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
          }
          onOpenIntelligence={(booking) => {
            setIntelligenceBooking(booking);
            setIntelligenceOpen(true);
          }}
          onNotify={notify}
        />

        {/* Automatic Waitlist & Slot Recovery */}
        <WaitlistPanel
          entries={waitlistEntries}
          waitlistTokens={waitlistTokens}
          userEmail={fbUser?.email || null}
          onAcceptSuccess={handleBookingCreated}
          onWaitlistTokenIssued={(entryId, token) =>
            setWaitlistTokens((prev) => ({ ...prev, [entryId]: token }))
          }
          onRefresh={triggerGlobalRefresh}
          onNotify={notify}
        />

        {/* Fetch.ai Multi-Agent Connectivity & Every Meeting Summary */}
        <MeetingSummariesSection
          health={health}
          bookings={mergedBookings}
          summariesData={summariesData}
          loadingSummaries={loadingSummaries}
          actorTokens={actorTokens}
          onOpenDrawer={(booking) => {
            setIntelligenceBooking(booking);
            setIntelligenceOpen(true);
          }}
          onBookFollowUp={(title, eventTypeId) => {
            setPrefillFollowUpTitle(title);
            const et = eventTypes.find((e) => e.id === eventTypeId);
            if (et) setSelectedEventType(et);
            scrollToSection('scheduler-section');
          }}
          onJumpToScheduler={() => scrollToSection('scheduler-section')}
          onRefresh={triggerGlobalRefresh}
          onNotify={notify}
        />
      </main>

      {/* Clean Site Footer */}
      <footer className="max-w-[1200px] mx-auto px-6 pb-10">
        <div className="border-t border-[#e5e7eb] pt-6 flex flex-wrap items-center justify-between gap-4 text-xs text-[#71717a]">
          <div className="flex flex-wrap items-center gap-2">
            <span className="font-display font-semibold text-[#111] text-sm">Cal.com</span>
            <span aria-hidden="true">·</span>
            <span>Scheduling, Two-Sided Commitments, Waitlist Recovery &amp; Fetch.ai Intelligence</span>
          </div>
          <div className="flex flex-wrap items-center gap-4">
            <button type="button" onClick={launchDemo} className="hover:text-[#111] cursor-pointer">
              Live Demo
            </button>
            <button type="button" onClick={() => scrollToSection('scheduler-section')} className="hover:text-[#111] cursor-pointer">
              Schedule
            </button>
            <button type="button" onClick={() => scrollToSection('bookings-section')} className="hover:text-[#111] cursor-pointer">
              Commitments
            </button>
            <button type="button" onClick={() => scrollToSection('waitlist-section')} className="hover:text-[#111] cursor-pointer">
              Waitlist
            </button>
            <button type="button" onClick={() => scrollToSection('summaries-section')} className="hover:text-[#111] cursor-pointer">
              Summaries
            </button>
            <a href={apiUrl('/api/docs')} target="_blank" rel="noreferrer" className="hover:text-[#111]">
              API Docs
            </a>
          </div>
        </div>
      </footer>

      {/* Floating Dot-Matrix Agent Widget (Preserved from Reference) */}
      <button
        type="button"
        className="agent-widget"
        aria-label="Open Meeting Intelligence"
        onClick={() => {
          if (!intelligenceBooking && mergedBookings[0]) {
            setIntelligenceBooking(mergedBookings[0]);
          }
          setIntelligenceOpen(true);
        }}
      >
        <svg viewBox="0 0 40 40" width="32" height="32">
          <g fill="#fff">
            <circle cx="20" cy="20" r="2.6" />
            <circle cx="26" cy="20" r="2.2" />
            <circle cx="14" cy="20" r="2.2" />
            <circle cx="20" cy="26" r="2.2" />
            <circle cx="20" cy="14" r="2.2" />
            <circle cx="25" cy="25" r="1.8" />
            <circle cx="15" cy="25" r="1.8" />
            <circle cx="15" cy="15" r="1.8" />
            <circle cx="25" cy="15" r="1.8" />
            <circle cx="30" cy="20" r="1.4" />
            <circle cx="10" cy="20" r="1.4" />
            <circle cx="20" cy="30" r="1.4" />
            <circle cx="20" cy="10" r="1.4" />
            <circle cx="29" cy="26" r="1.1" />
            <circle cx="11" cy="26" r="1.1" />
            <circle cx="11" cy="14" r="1.1" />
            <circle cx="29" cy="14" r="1.1" />
          </g>
        </svg>
      </button>

      {/* Fetch.ai Meeting Intelligence Drawer */}
      <IntelligenceDrawer
        open={intelligenceOpen}
        onClose={() => setIntelligenceOpen(false)}
        bookings={mergedBookings}
        selectedBooking={intelligenceBooking}
        onSelectBooking={setIntelligenceBooking}
        actorTokens={actorTokens}
        onBookFollowUp={(title, eventTypeId) => {
          setPrefillFollowUpTitle(title);
          const et = eventTypes.find((e) => e.id === eventTypeId);
          if (et) setSelectedEventType(et);
          scrollToSection('scheduler-section');
        }}
        onSummaryUpdated={triggerGlobalRefresh}
        onNotify={notify}
      />

      {/* Host Event Types, Schedules & Webhooks Console */}
      <HostConsoleModal
        open={hostConsoleOpen}
        onClose={() => setHostConsoleOpen(false)}
        eventTypes={eventTypes}
        selectedEventType={selectedEventType}
        onRefreshCatalog={triggerGlobalRefresh}
        onNotify={notify}
      />
    </div>
  );
}

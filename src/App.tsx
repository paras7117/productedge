import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { onAuthStateChanged, signInWithPopup, signOut, type User } from 'firebase/auth';
import { Bell, Check, Layers, Megaphone, Rocket, Settings } from 'lucide-react';
import {
  auth,
  googleAuthProvider,
  syncUserProfileToFirestore,
  testFirestoreConnection,
} from './lib/firebase.ts';
import {
  apiRequest,
  setAuthToken,
  type AllMeetingSummariesResponse,
  type BookingWithCommitment,
  type EventType,
  type HealthStatus,
  type InsightsData,
  type NotificationItem,
  type WaitlistEntry,
} from './lib/api.ts';
import { BookingScheduler } from './components/BookingScheduler.tsx';
import { BookingsCommitmentPanel } from './components/BookingsCommitmentPanel.tsx';
import { WaitlistPanel } from './components/WaitlistPanel.tsx';
import { IntelligenceDrawer } from './components/IntelligenceDrawer.tsx';
import { HostConsoleModal } from './components/HostConsoleModal.tsx';
import { MeetingSummariesSection } from './components/MeetingSummariesSection.tsx';

function getTeamIcon(slug: string) {
  if (slug === 'marketing') return <Megaphone className="w-[18px] h-[18px]" />;
  if (slug === 'sales') return <Rocket className="w-[18px] h-[18px]" />;
  if (slug === 'engineering') return <Settings className="w-[18px] h-[18px]" />;
  return <Layers className="w-[18px] h-[18px]" />;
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
  const [health, setHealth] = useState<HealthStatus | null>(null);
  const [summariesData, setSummariesData] = useState<AllMeetingSummariesResponse>({
    summaries: [],
    actionItemsBySummary: {},
  });
  const [loadingSummaries, setLoadingSummaries] = useState(false);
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
        apiRequest<{ eventTypes: EventType[] }>('/api/event-types'),
        apiRequest<InsightsData>('/api/insights'),
      ]);
      setEventTypes(etRes.eventTypes);
      setInsights(insRes);
      setSelectedEventType((prev) => {
        if (prev) {
          return etRes.eventTypes.find((e) => e.id === prev.id) || etRes.eventTypes[0] || null;
        }
        return etRes.eventTypes[0] || null;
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
        apiRequest<{ bookings: BookingWithCommitment[] }>('/api/bookings'),
        apiRequest<{ notifications: NotificationItem[] }>('/api/notifications'),
      ]);
      setBookings(bRes.bookings);
      setNotifications(nRes.notifications);
    } catch {
      // Keep UI responsive
    } finally {
      setLoadingBookings(false);
    }
  }, [fbUser]);

  const loadWaitlist = useCallback(async () => {
    if (!selectedEventType) return;
    try {
      const res = await apiRequest<{ entries: WaitlistEntry[] }>(
        `/api/waitlist?eventTypeId=${encodeURIComponent(selectedEventType.id)}`
      );
      setWaitlistEntries(res.entries);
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
        }).catch(() => ({ summaries: [], actionItemsBySummary: {} })),
      ]);
      if (healthRes) setHealth(healthRes);
      setSummariesData(sumRes);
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

  // Real-time WebSocket subscription on port 3000 (/ws)
  useEffect(() => {
    const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
    const wsUrl = `${proto}//${window.location.host}/ws`;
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
            if (msg.type === 'waitlist:invited' && msg.data?.entry?.id) {
              // Capture waitlist token if applicable
            }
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

  const handleBookingCreated = (payload: {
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
  };

  const handleMarkNotifRead = async (id: string) => {
    try {
      await apiRequest(`/api/notifications/${id}/read`, { method: 'PATCH' });
      setNotifications((prev) => prev.map((n) => (n.id === id ? { ...n, is_read: 1 } : n)));
    } catch {
      // ignore
    }
  };

  const scrollToSection = (id: string) => {
    document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' });
  };

  // Build SVG path from real insights series
  const chartPaths = useMemo(() => {
    const pts = insights?.series || [];
    if (pts.length === 0) {
      return {
        line: 'M0,105 L400,105',
        fill: 'M0,105 L400,105 L400,120 L0,120 Z',
      };
    }
    if (pts.length === 1) {
      const y = Math.max(20, 105 - Math.min(80, pts[0].count * 12));
      return {
        line: `M0,${y} L400,${y}`,
        fill: `M0,${y} L400,${y} L400,120 L0,120 Z`,
      };
    }
    const maxCount = Math.max(1, ...pts.map((p) => p.count));
    const coords = pts.map((p, idx) => {
      const x = Math.round((idx / (pts.length - 1)) * 400);
      const y = Math.round(105 - (p.count / maxCount) * 80);
      return `${x},${y}`;
    });
    const line = `M${coords.join(' L')}`;
    const fill = `${line} L400,120 L0,120 Z`;
    return { line, fill };
  }, [insights]);

  const unreadCount = notifications.filter((n) => !n.is_read).length;

  return (
    <div className="min-h-screen bg-white text-[#212121]">
      {/* Floating Navbar (Preserved from supplied kal.com HTML/CSS) */}
      <header className="nav-shell">
        <nav className="nav-container">
          <a href="/" className="logo">
            kal.com
          </a>

          <ul className="nav-links">
            <li>
              <button type="button" onClick={() => scrollToSection('scheduler-section')}>
                Schedule
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('bookings-section')}>
                Commitments
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('waitlist-section')}>
                Waitlist
              </button>
            </li>
            <li>
              <button type="button" onClick={() => scrollToSection('summaries-section')}>
                Summaries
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
                Intelligence
              </button>
            </li>
            <li>
              <button
                type="button"
                onClick={() => {
                  if (!fbUser) {
                    void handleSignIn();
                    return;
                  }
                  setHostConsoleOpen(true);
                }}
              >
                Host Console
              </button>
            </li>
            <li>
              <a href="/api/docs" target="_blank" rel="noreferrer">
                API Docs
              </a>
            </li>
          </ul>

          <div className="nav-actions relative">
            <div className="avatar-stack">
              <div className="avatar av-1" />
              <div className="avatar av-2" />
            </div>

            {fbUser && (
              <div className="relative">
                <button
                  type="button"
                  aria-label="Notifications"
                  onClick={() => setShowNotifPopover((v) => !v)}
                  className="relative p-2 rounded-[8px] hover:bg-white text-[#212121] cursor-pointer"
                >
                  <Bell className="w-4 h-4" />
                  {unreadCount > 0 && (
                    <span className="absolute -top-0.5 -right-0.5 text-[10px] font-mono font-bold bg-[#e8602a] text-white rounded-full px-1 tabular-nums">
                      {unreadCount}
                    </span>
                  )}
                </button>

                {showNotifPopover && (
                  <div className="absolute right-0 mt-2 w-80 bg-white border border-[#dbdbdb] rounded-[14px] shadow-xl p-3 z-50 space-y-2 max-h-96 overflow-y-auto">
                    <div className="flex items-center justify-between text-xs font-semibold text-[#212121] pb-1 border-b border-[#f2f2f2]">
                      <span>Notifications</span>
                      <span className="tabular-nums">{unreadCount} unread</span>
                    </div>
                    {notifications.length === 0 ? (
                      <div className="text-xs text-[#6b6b6b] py-3 text-center">No notifications yet.</div>
                    ) : (
                      notifications.map((n) => (
                        <div
                          key={n.id}
                          className={`p-2.5 rounded-[10px] text-xs border ${
                            n.is_read ? 'bg-white border-[#f2f2f2] text-[#6b6b6b]' : 'bg-[#fdf5f2] border-[#f5d0c1]'
                          }`}
                        >
                          <div className="flex items-start justify-between gap-2">
                            <span className="font-semibold text-[#212121]">{n.title}</span>
                            {!n.is_read && (
                              <button
                                type="button"
                                onClick={() => handleMarkNotifRead(n.id)}
                                title="Mark as read"
                                className="text-[#575757] hover:text-[#212121] cursor-pointer"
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

            {fbUser ? (
              <button
                type="button"
                onClick={handleSignOut}
                className="text-sm font-medium text-[#212121] hover:text-[#6b6b6b] cursor-pointer whitespace-nowrap"
              >
                {fbUser.email?.split('@')[0]} · Sign out
              </button>
            ) : (
              <button
                type="button"
                onClick={handleSignIn}
                className="text-sm font-medium text-[#212121] hover:text-[#6b6b6b] cursor-pointer whitespace-nowrap"
              >
                Sign in
              </button>
            )}

            <button
              type="button"
              onClick={() => scrollToSection('scheduler-section')}
              className="btn-kal btn-kal-sm btn-kal-dark"
            >
              Get started
            </button>
          </div>
        </nav>
      </header>

      {/* Toast Notification */}
      {toast && (
        <div
          role="status"
          className={`fixed top-20 right-6 z-50 max-w-sm rounded-[14px] px-4 py-3 text-sm shadow-lg border ${
            toast.kind === 'error'
              ? 'bg-white border-[#ef4444] text-[#991b1b]'
              : 'bg-[#212121] border-[#212121] text-white'
          }`}
        >
          {toast.text}
        </div>
      )}

      <main className="pb-20">
        {/* Hero Section (Preserved) */}
        <section className="hero">
          <div className="hero-content">
            <h1 className="hero-title">Get more meetings. Close more deals. Make more money.</h1>
            <p className="hero-subtitle">
              Unlock enterprise success with a streamlined booking process, two-sided commitment verification,
              automatic waitlist recovery, and Fetch.ai meeting intelligence.
            </p>
          </div>
        </section>

        {/* Dashboard Preview Section (Preserved 2-Card Grid wired to live DB) */}
        <section className="dashboard-preview">
          <div className="preview-grid">
            {/* Left Card: Live Team Routing */}
            <div className="kal-card">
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

            {/* Right Card: Live Insights from Database */}
            <div className="kal-card">
              <div className="insights-header">
                <h2 className="insights-title">Insights</h2>
                <span className="insights-period">Live workspace</span>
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

              <div className="chart-area">
                <svg className="w-full h-full block" viewBox="0 0 400 120" preserveAspectRatio="none">
                  <defs>
                    <linearGradient id="chartGrad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor="#212121" stopOpacity="0.15" />
                      <stop offset="100%" stopColor="#212121" stopOpacity="0" />
                    </linearGradient>
                  </defs>
                  <path d={chartPaths.fill} fill="url(#chartGrad)" />
                  <path d={chartPaths.line} fill="none" stroke="#212121" strokeWidth="2.5" strokeLinecap="round" />
                </svg>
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

      {/* Floating Agent Widget (Preserved dot-matrix Kal.ai widget) */}
      <button
        type="button"
        className="agent-widget"
        aria-label="Open Kal.ai Meeting Intelligence"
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

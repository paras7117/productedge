export const openApiSpec = {
  openapi: '3.0.3',
  info: {
    title: 'Kal.com Extended API — Commitment Engine, Slot Recovery & Fetch.ai Intelligence',
    version: '1.0.0',
    description:
      'Production API for two-sided meeting commitments, atomic waitlist slot recovery, and Fetch.ai multi-agent meeting intelligence.',
  },
  servers: [{ url: '/api', description: 'Primary API Gateway' }],
  components: {
    securitySchemes: {
      bearerAuth: {
        type: 'http',
        scheme: 'bearer',
        bearerFormat: 'Firebase ID Token',
      },
      actionToken: {
        type: 'apiKey',
        in: 'header',
        name: 'X-Action-Token',
      },
    },
  },
  paths: {
    '/health': {
      get: {
        summary: 'Health check',
        responses: { '200': { description: 'Backend operational' } },
      },
    },
    '/auth/me': {
      get: {
        summary: 'Get authenticated user profile and timezone',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'User profile' } },
      },
      patch: {
        summary: 'Update authenticated user display name or timezone',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Updated profile' } },
      },
    },
    '/event-types': {
      get: {
        summary: 'List team event types and commitment policies',
        responses: { '200': { description: 'Array of event types' } },
      },
      post: {
        summary: 'Create a new event type with default weekly availability and commitment policy',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Event type created' }, '409': { description: 'Slug already exists' } },
      },
    },
    '/event-types/{id}': {
      patch: {
        summary: 'Update event type metadata or duration',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Event type updated' } },
      },
      delete: {
        summary: 'Archive an event type',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Event type archived' } },
      },
    },
    '/event-types/{id}/commitment-config': {
      patch: {
        summary: 'Configure commitment timeline, reminders, and non-response policy',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Updated event type policy' },
          '403': { description: 'Forbidden' },
        },
      },
    },
    '/schedules/{eventTypeId}': {
      get: {
        summary: 'Get weekly availability windows for an event type',
        parameters: [{ name: 'eventTypeId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Weekly availability windows' } },
      },
      put: {
        summary: 'Replace weekly availability windows for an event type',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'eventTypeId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Updated schedule' } },
      },
    },
    '/availability': {
      get: {
        summary: 'Check slot availability and waitlist counts for an event type & date',
        parameters: [
          { name: 'eventTypeId', in: 'query', required: true, schema: { type: 'string' } },
          { name: 'date', in: 'query', required: true, schema: { type: 'string', example: '2026-12-01' } },
        ],
        responses: { '200': { description: 'Slots list with AVAILABLE / BOOKED / RECOVERY_HOLD statuses' } },
      },
    },
    '/bookings': {
      get: {
        summary: 'List bookings scoped to authenticated user (or all for admin)',
        security: [{ bearerAuth: [] }],
        parameters: [
          { name: 'page', in: 'query', schema: { type: 'integer', default: 1 } },
          { name: 'limit', in: 'query', schema: { type: 'integer', default: 20 } },
        ],
        responses: { '200': { description: 'Paginated bookings with commitment state' } },
      },
      post: {
        summary: 'Create a booking with atomic slot lock and two-sided commitment scheduling',
        responses: {
          '201': { description: 'Booking and commitment created' },
          '409': { description: 'Slot unavailable / double-booking conflict' },
        },
      },
    },
    '/bookings/{id}': {
      get: {
        summary: 'Retrieve booking details, commitment history, cancellation logs, and intelligence',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking details' }, '403': { description: 'Forbidden' } },
      },
      patch: {
        summary: 'Update booking notes or title',
        security: [{ bearerAuth: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking updated' } },
      },
    },
    '/bookings/{id}/cancel': {
      post: {
        summary: 'Cancel booking, log reason, and trigger automatic waitlist slot recovery',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Booking cancelled and slot recovery evaluated' } },
      },
    },
    '/bookings/{id}/reschedule': {
      post: {
        summary: 'Atomically reschedule booking to a new slot, reset two-sided commitment, and recover vacated slot',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Booking rescheduled atomically' },
          '409': { description: 'Target slot unavailable or booking closed' },
        },
      },
    },
    '/bookings/{id}/ics': {
      get: {
        summary: 'Export booking as an RFC 5545 .ics calendar invitation',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'text/calendar payload' } },
      },
    },
    '/webhooks': {
      get: {
        summary: 'List webhook subscriptions for authenticated host',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Webhook subscriptions' } },
      },
      post: {
        summary: 'Create SSRF-validated webhook subscription for booking/commitment/waitlist events',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Webhook created' }, '400': { description: 'Invalid or forbidden URL' } },
      },
    },
    '/commitments/{id}/respond': {
      post: {
        summary: 'Submit YES (Confirm Commitment) or NO (Release Slot) response',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: {
          '200': { description: 'Commitment response recorded' },
          '403': { description: 'Unauthorized actor' },
          '409': { description: 'Duplicate or finalized commitment' },
        },
      },
    },
    '/commitments/{id}/history': {
      get: {
        summary: 'Retrieve commitment status and full response audit history',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Commitment state and response log' } },
      },
    },
    '/waitlist': {
      get: {
        summary: 'Retrieve waitlist queue entries and position',
        parameters: [
          { name: 'eventTypeId', in: 'query', schema: { type: 'string' } },
          { name: 'slotStart', in: 'query', schema: { type: 'string' } },
        ],
        responses: { '200': { description: 'Waitlist entries' } },
      },
      post: {
        summary: 'Join waitlist for a booked slot',
        responses: { '201': { description: 'Added to waitlist' }, '409': { description: 'Already waitlisted' } },
      },
    },
    '/waitlist/{id}/accept': {
      post: {
        summary: 'Atomically accept a waitlist invitation and claim the recovered slot',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Slot claimed and new booking created' }, '409': { description: 'Race conflict or expired' } },
      },
    },
    '/waitlist/{id}/decline': {
      post: {
        summary: 'Decline waitlist invitation and advance queue to next eligible attendee',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Declined and queue advanced' } },
      },
    },
    '/waitlist/{id}/leave': {
      delete: {
        summary: 'Leave waitlist queue',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Removed from waitlist' } },
      },
    },
    '/waitlist/process-expired': {
      post: {
        summary: 'Process expired waitlist invitations and advance queue',
        security: [{ bearerAuth: [] }],
        responses: { '200': { description: 'Expired invitations processed' } },
      },
    },
    '/intelligence/transcripts': {
      post: {
        summary: 'Submit grounded meeting transcript or notes for a booking',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: { '201': { description: 'Transcript or notes saved' } },
      },
    },
    '/intelligence/summaries': {
      get: {
        summary: 'List Fetch.ai meeting summaries and action items across all accessible meetings',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: {
          '200': { description: 'Authorized meeting summaries with extracted action items' },
        },
      },
      post: {
        summary: 'Trigger Fetch.ai MeetingIntelligenceAgent + Gemini summary and action item extraction',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        responses: {
          '201': { description: 'Structured summary and action items created' },
          '503': { description: 'AI service unavailable' },
        },
      },
    },
    '/intelligence/bookings/{bookingId}': {
      get: {
        summary: 'Retrieve summary, transcripts, action items, and follow-up recommendations for a booking',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'bookingId', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Meeting intelligence payload' } },
      },
    },
    '/intelligence/action-items/{id}': {
      patch: {
        summary: 'Update action item completion status or priority',
        security: [{ bearerAuth: [] }, { actionToken: [] }],
        parameters: [{ name: 'id', in: 'path', required: true, schema: { type: 'string' } }],
        responses: { '200': { description: 'Action item updated' } },
      },
    },
    '/intelligence/follow-ups': {
      post: {
        summary: 'Schedule follow-up reminder or connect meeting outcome to future booking',
        security: [{ bearerAuth: [] }],
        responses: { '201': { description: 'Follow-up scheduled' } },
      },
    },
  },
};

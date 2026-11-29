# Firestore Security Specification (Phase 0 TDD)

## 1. Data Invariants
1. Public user documents (`/users/{userId}`) must never contain PII (`email`, phone, address).
2. Private user PII (`/users/{userId}/private/{docId}`) is readable and writable strictly by the verified owner (`request.auth.uid == userId && request.auth.token.email_verified == true`), and users cannot self-assign elevated roles (`ADMIN`).
3. Notification documents (`/userNotifications/{notificationId}`) are strictly isolated to `resource.data.uid == request.auth.uid` on both `get` and `list`, and `incoming().uid == request.auth.uid` on `create`.
4. All document IDs must pass `isValidId(id)` (`^[a-zA-Z0-9_\-]+$`, max 128 chars).
5. All `createdAt` and `updatedAt` timestamps must match `request.time`, and `createdAt` and `uid` are immutable on update.

## 2. The "Dirty Dozen" Attack Payloads (All Must Return PERMISSION_DENIED)
1. Unauthenticated read on `/users/u1/private/info`.
2. Authenticated user `u2` reading `/users/u1/private/info` (PII leak test).
3. Unverified email (`email_verified: false`) attempting `create` on `/users/u1`.
4. Shadow field injection (`{ uid: "u1", displayName: "A", timezone: "UTC", isAdmin: true, createdAt: serverTimestamp, updatedAt: serverTimestamp }`) on `/users/u1`.
5. Privilege escalation setting `role: "ADMIN"` on `/users/u1/private/info`.
6. Path ID poisoning with 500-char ID or invalid characters (`../etc`) on `/users/{id}`.
7. Spoofed `createdAt` timestamp not equal to `request.time` on `create`.
8. Mutating immutable `uid` or `createdAt` during `update`.
9. Oversized `displayName` (>120 chars) or `message` (>1000 chars) Denial-of-Wallet payload.
10. Blanket `list` query on `/userNotifications` by user `u2` attempting to read `u1` notifications.
11. Creating a notification on `/userNotifications/n1` with `uid: "victim_uid"` while authenticated as `"attacker_uid"`.
12. Modifying notification `title` or `bookingId` during `update` instead of only `isRead` and `updatedAt`.

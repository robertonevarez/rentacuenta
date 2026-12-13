# rentacuenta: technical architecture

Status: draft for review, 2026-11-17 (day 4 of the build). Source of truth for product decisions: `docs/decisions.md`. This document adds the technical design on top of it and never overrides it. Anything that had to be chosen here without a decision is listed in section 13.

Facts about external systems were checked on 2026-11-17 against:

- Pey API reference, version 2026-10-20: https://docs.pey.mx/docs/api/codi-api
- Convex docs: https://docs.convex.dev
- Next.js blog (16.4 is the current minor): https://nextjs.org/blog/next-16-4
- Vercel Node.js versions: https://vercel.com/docs/functions/runtimes/node-js/node-js-versions

---

## 1. Overview and component boundaries

| Component | Owns | Talks to |
| --- | --- | --- |
| Convex (`/convex`) | All data, all business rules, auth, money-safety guards, Pey calls (actions), Pey webhook (HTTP action), crons, the score | Pey (HTTPS out), Pey webhooks (HTTPS in), iOS app (WebSocket), Next.js server (HTTPS) |
| iOS app (`/ios`) | UI only: one home for landlords and tenants, Keychain session, QR rendering, PDF receipts generated on the device | Convex only, through ConvexMobile. It never calls Pey. |
| Web (`/web`) | Server-rendered public pages: landing `/`, tenant page `/t/[token]`, lender report `/r/[token]`, sample `/r/ejemplo`, invite page `/i/[token]`, privacy notice `/privacidad` | Convex only, from the Next.js server (`fetchQuery`/`preloadQuery`). The browser needs a live Convex connection only on `/t/[token]`. |
| Pey (`api.pey.mx`) | CoDi® push (`POST /codi/pn`), CoDi® QR (`POST /codi/qr`), bank account registration (`POST /bank-account`, `GET /bank-account/:id`), signed webhooks | Banxico CoDi®. It holds no funds for us. Money settles directly in the landlord's CLABE. |

Rules that hold across all components:

- Only Convex holds secrets: the Pey key, the webhook secret and the code pepper (`PIN_PEPPER`). Clients hold a session token or a URL token, nothing else.
- Every public Convex function takes its credential as an argument (`sessionToken`, or a URL `token`) and authorizes inside the function. Convex auth providers are not used.
- Everything that touches money or Pey is an `internal*` function. Public functions only create intent rows and schedule internal actions.
- Money is integer centavos everywhere in Convex. It becomes pesos only at the Pey boundary (`pesos = centavos / 100`) and on display.
- "Today" means the Mexico City calendar date (`YYYY-MM-DD`). Mexico City is UTC-6 all year (no DST). The date is computed in mutations and actions as `new Date(Date.now() - 6h)` in UTC, and stored in `app_state` for queries.

---

## 2. Data model (`convex/schema.ts`)

Conventions:

- `Id<"x">` references.
- Dates are `YYYY-MM-DD` strings in Mexico City time. Instants are `number` milliseconds since the epoch.
- Money fields end in `Centavos` and are always `v.number()` holding an integer. Do not use `v.int64()`: Swift and JSON clients cannot send BigInt easily.
- Phones are 10-digit strings with no country code. This is the format Pey's `phoneNumber` uses (`^[0-9]{10}$`). A valid number never starts with 0 or 1 (Mexico's numbering plan since August 2019). The backend (`normalizePhone` in `convex/lib/validation.ts`) and the app (`Phone` in RentacuentaCore) accept any common written form and reduce it to the 10 digits: spaces, dashes, dots and parentheses are ignored, and the prefixes `+52`, `+52 1`, `00 52`, `044`, `045` and `01` are removed when a 10-digit national number follows. The app shows numbers grouped by area code: "55 1234 5678" for the 2-digit codes (55, 56, 33, 81) and "664 123 4567" for the rest.
- `seeded: v.optional(v.boolean())` appears on every table the demo seed writes. `sessions` does not have it; the demo reset deletes sessions through their seeded users.

### users
One row per person. A user is a landlord, a tenant or both, depending on the data linked to them.

| Field | Type | Notes |
| --- | --- | --- |
| phone | string | unique, 10 digits |
| name | string | |
| pinHash, pinSalt, pinIterations, failedPinCount, lockLevel, lockedUntil | optional | left over from the PIN login that SMS codes replaced (2026-11-19); new rows don't have them |
| lastMode | optional "landlord" \| "tenant" | unused, left from the dropped mode switch; old rows may carry it |
| createdAt | number | |

Indexes: `by_phone [phone]`, `by_seeded [seeded]` (the demo cast for `auth.demoAccounts`).

### sms_codes
One row per code sent (or, in static mode, issued).

| Field | Type | Notes |
| --- | --- | --- |
| phone | string | 10 digits |
| codeHash | string | SHA-256 of `PIN_PEPPER:sms:phone:code` |
| createdAt, expiresAt | number | a code lasts 10 minutes |
| attempts | number | wrong tries; 5 burns the code |
| verifiedAt | optional number | set when the right code is entered |
| signupTokenHash | optional string | SHA-256 of the sign-up token, for a verified phone with no account yet |
| usedAt | optional number | set when the code signs in, finishes sign-up, or is replaced by a newer one |

Indexes: `by_phone [phone, createdAt]`, `by_signup_token [signupTokenHash]`.

### sessions
| Field | Type | Notes |
| --- | --- | --- |
| userId | Id<"users"> | |
| tokenHash | string | SHA-256 of the raw token, hex. The raw token is never stored. |
| createdAt, expiresAt, lastUsedAt | number | expiresAt starts at createdAt + 180 days and slides: a use more than a day after lastUsedAt sets lastUsedAt = now and expiresAt = now + 180 days |
| deviceLabel | optional string | |

Indexes: `by_token_hash [tokenHash]`, `by_user [userId]`.

### bank_accounts
| Field | Type | Notes |
| --- | --- | --- |
| landlordId | Id<"users"> | |
| peyBankAccountId | optional string | ULID returned by Register Bank Account |
| alias, holderName | string | Pey `alias` and `name` (legal holder name) |
| entity | "PERSON" \| "BUSINESS" | |
| clabe | string | 18 digits. Returned only to its owner. |
| status | "REGISTERING" \| "REGISTER_FAILED" \| "PENDING" \| "PROCESSING" \| "ACTIVE" \| "ERROR" | the last four mirror Pey `codiStatus` |
| errorMessage | optional string | Pey `errorMessage` or the local request error |
| isPeyTestAccount | boolean | true when clabe = `012180015826225713` |
| mode | "fake" \| "live" | which Pey mode registered it. A fake row on a deployment now running live Pey reads as ERROR everywhere (`accountStatus` in `convex/lib/accounts.ts`), since it never reached a bank. |
| lastCheckedAt, activatedAt | optional number | |
| createdAt | number | |

Indexes: `by_landlord [landlordId]`, `by_pey_id [peyBankAccountId]`, `by_status [status]`.

### units
`landlordId`, `label` (for example "Depto 3"), `address` (optional string), `archivedAt` (optional number), `createdAt`. Index: `by_landlord [landlordId]`.

### tenants
This is the landlord's record of a tenant. It is linked to a `users` row once a user with that phone exists.

`landlordId`, `name`, `phone`, `userId` (optional Id<"users">), `createdAt`. Indexes: `by_landlord [landlordId]`, `by_phone [phone]`, `by_user [userId]`.

### leases
| Field | Type | Notes |
| --- | --- | --- |
| landlordId | Id<"users"> | |
| unitId | Id<"units"> | |
| tenantId | Id<"tenants"> | |
| bankAccountId | Id<"bank_accounts"> | must be ACTIVE before any charge is sent |
| rentCentavos | number | for example 1,250,000 = $12,500.00 |
| dueDay | number | 1-31. In shorter months the due date is clamped to the last day of the month. |
| startDate | string | `leases.create` accepts only the stored today, or the 1st of next month when this month's due date has passed. A month is charged only if its due date is on or after startDate. |
| endDate | optional string | A month is charged only if its due date is on or before endDate. |
| status | "active" \| "ended" | A future endDate keeps the lease active; the midnight job ends it once today > endDate. |
| createdFrom | "landlord" \| "invite" | |
| seeded | optional boolean | |

Indexes: `by_landlord [landlordId]`, `by_tenant [tenantId]`, `by_status [status]`.

### charges
One rent charge per lease per month (`kind: "rent"`, or no kind on rows written before 2026-11-24), plus any number of "otros cobros" (`kind: "extra"`): one-off charges the landlord adds, such as the deposit or a water bill. An extra has its own numRef, CoDi® requests, declarations and receipt, reads Pendiente/Atrasado/Pagado like rent (the midnight job marks it late after the same 3 days of grace) and is never part of the score, the lender report, the twelve-month strip, `unpaidCount` or the 08:07 pushes. Every rent-only reader goes through `isRent` in `convex/lib/charges.ts`; `rentChargeFor` finds a lease's rent charge for a period, so the uniqueness check of `ensureCharge` and `syncCurrentCharge` ignores extras.

| Field | Type | Notes |
| --- | --- | --- |
| leaseId, landlordId, tenantId | ids | landlordId and tenantId are copied in for indexing |
| kind | optional "rent" \| "extra" | missing means rent |
| category | optional "deposit" \| "maintenance" \| "water" \| "electricity" \| "gas" \| "other" | extras only |
| label | optional string | extras only: "Depósito", "Mantenimiento", "Agua", "Luz", "Gas", or the landlord's own name for "other" (spaces collapsed, 1-24 characters) |
| period | string | `YYYY-MM`; for an extra, the month of its due date |
| dueDate | string | |
| graceEndDate | string | dueDate + 3 days |
| amountCentavos | number | normally lease.rentCentavos (see the demo note in section 13) |
| numRef | string | 1-7 digits, unique per deployment, assigned at creation |
| status | "scheduled" \| "sent" \| "paid" \| "late" \| "expired" | section 3 |
| paidVia | optional "codi" \| "declared" | |
| paidAt | optional number | from Pey `datePaid` × 1000 |
| paidDate | optional string | Mexico City date of paidAt |
| daysLate | optional number | max(0, paidDate − dueDate) in days |
| paidPaymentId | optional Id<"payments"> | the payment that settled it |
| autoDuePushAt, autoReminderPushAt | optional number | claim markers for the 08:07 job |
| demoLive | optional boolean | the on-stage 0.01 charge |
| seeded | optional boolean | |

Indexes: `by_lease_period [leaseId, period]` (enforces one rent charge per period by checking before insert; extras share it), `by_landlord_period [landlordId, period]`, `by_landlord_status_period [landlordId, status, period]` (earlier unpaid charges for Cobros), `by_tenant [tenantId, dueDate]`, `by_status_due [status, dueDate]`, `by_due [dueDate]`, `by_num_ref [numRef]`.

### payment_attempts
One per push or QR request sent to Pey.

| Field | Type | Notes |
| --- | --- | --- |
| chargeId | Id<"charges"> | |
| kind | "push" \| "qr" | |
| initiatedBy | "landlord" \| "tenant_app" \| "tenant_web" \| "cron_due" \| "cron_reminder" | |
| initiatedByUserId | optional Id<"users"> | |
| phone | optional string | push only |
| amountCentavos | number | |
| numRef | string | copied from the charge |
| status | "created" \| "pending" \| "paid" \| "expired" \| "failed" | section 3 |
| peyTransactionId | optional string | push: `transactionId` from the response |
| peyCodiId | optional string | push: `codiId` (20-digit Banxico folio) |
| peyQrId | optional string | QR: `id` (IDC) from the response |
| qrString | optional string | QR payload rendered by the clients |
| expirationSeconds | number | 600 for QR. For push, from env, at least 360. |
| expiresAt | optional number | set once Pey accepts the request |
| failureCode | optional string | guard code (section 4) or Pey `error.type` |
| failureMessage, peyRequestId | optional string | |
| mode | "fake" \| "live" | |
| createdAt, sentAt, paidAt | number / optional | |

Indexes: `by_charge [chargeId, createdAt]`, `by_pey_tx [peyTransactionId]`, `by_pey_qr [peyQrId]`, `by_status_expires [status, expiresAt]`.

### payments
One per confirmed CoDi® transaction. This is the ledger of money received, kept separate from attempts because one QR can be paid twice.

| Field | Type | Notes |
| --- | --- | --- |
| peyTransactionId | string | unique, the idempotency key |
| chargeId | optional Id<"charges"> | missing when unmatched |
| attemptId | optional Id<"payment_attempts"> | |
| type | "codi.pn.payment_received" \| "codi.qr.payment_received" \| "seed" | |
| amountCentavos | number | round(amount × 100) |
| datePaid | number | ms |
| matchedBy | "pey_id" \| "num_ref" \| "none" | |
| isDuplicate | boolean | true when the charge was already paid. Recorded, never shown in the apps. |
| amountMismatch | boolean | |
| trackingKey | optional string | from `metadata.trackingKey` (the SPEI tracking key) |
| bankAccountPeyId | optional string | |
| webhookEventId | optional Id<"webhook_events"> | |
| seeded | optional boolean | |

Indexes: `by_pey_tx [peyTransactionId]`, `by_charge [chargeId]`.

### webhook_events
`webhookId` (string, the `webhook-id` header), `type` (string), `receivedAt` (number), `rawBody` (string, as received), `outcome` ("matched" \| "duplicate_event" \| "duplicate_payment" \| "unmatched" \| "other_env" \| "bank_account_updated" \| "ignored" \| "error"), `peyTransactionId` (optional), `paymentId` (optional), `simulated` (boolean, true for fake-Pey events). Indexes: `by_webhook_id [webhookId]`, `by_pey_tx [peyTransactionId]`. Bodies that fail signature verification are not stored. They are only logged.

### declared_payments
`chargeId`, `leaseId`, `landlordId`, `paidDate` (string), `amountCentavos`, `method` ("efectivo" \| "transferencia" \| "otro"), `note` (optional), `declaredAt`, `undoneAt` (optional). Index: `by_charge [chargeId]`, `by_lease [leaseId]`.

### tenant_links
These back the tenant web page `/t/<token>`.

`tenantId`, `leaseId`, `token` (string, 22-char base64url of 16 random bytes), `createdByUserId`, `createdAt`, `revokedAt` (optional). Indexes: `by_token [token]`, `by_tenant [tenantId]`. At most one non-revoked row per tenant. The raw token is stored so the landlord can share the link again (see section 13).

### share_links
These back the lender report `/r/<token>`.

`tenantUserId` (Id<"users">), `token`, `label` (optional, for example "Banco X"), `consentAt` (number), `consentTextVersion` (string), `createdAt`, `expiresAt` (createdAt + 30 days), `revokedAt` (optional), `viewCount` (number), `lastViewedAt` (optional). Indexes: `by_token [token]`, `by_tenant_user [tenantUserId]`.

### invites
These come from the tenant-invites-landlord flow.

`fromUserId` (the tenant), `landlordPhone`, `landlordName` (optional), `unitLabel`, `rentCentavos`, `dueDay`, `startDate`, `token`, `status` ("pending" \| "accepted" \| "declined" \| "revoked" \| "expired"), `createdAt`, `expiresAt` (createdAt + 14 days), `acceptedByUserId` (optional), `leaseId` (optional), `respondedAt` (optional). Indexes: `by_token [token]`, `by_landlord_phone [landlordPhone, status]`, `by_from [fromUserId]`.

### allowed_phones
The push allow-list.

`phone`, `label`, `addedAt`. Index: `by_phone [phone]`. Rows are written only by internal mutations (dashboard or `npx convex run`). An empty table means no push is ever sent.

### app_state
A key-value table. `key` (string), `value` (string), `updatedAt`. Index: `by_key [key]`. Keys:

- `today`: the Mexico City date, written by the midnight job and by the demo reset.
- `numRefSeq`: the last numRef issued. It runs from 1 to 9,999,999, then wraps, and any value still in use is skipped.
- `lastMidnightRun`, `lastMorningRun`: audit markers.

### push_tokens
One row per iPhone that allowed Avisos (APNs notifications, not CoDi® pushes; see "Avisos (APNs)" in section 5).

`userId`, `token` (the APNs device token, lowercase hex), `environment` ("development" \| "production", the APNs environment the build was signed for), `createdAt`, `updatedAt`. Indexes: `by_token [token]`, `by_user [userId]`. Written by `push.register` (a token that signs in to another account moves to it) and `push.unregister`; rows APNs reports dead are deleted on delivery.

### notifications
One row per Avisos notification, recorded before it is sent.

`kind` ("payment_received" \| "due_tomorrow" \| "late" \| "new_charge" \| "test"), `userId`, `role` (optional, "landlord" \| "tenant"), `chargeId` (optional), `title`, `body`, `status` ("queued" \| "sent" \| "fake" \| "failed" \| "skipped"), `detail` (optional: the APNs reason or why it was skipped), `tokenCount`, `sentCount` (optional), `createdAt`, `deliverAt` (optional, for the 09:00 late notice), `deliveredAt` (optional). Indexes: `by_kind_charge_user [kind, chargeId, userId]` (the once-per-charge dedupe), `by_user [userId, createdAt]`.

---

## 3. State machines

### Charge

| From | To | Trigger | Who |
| --- | --- | --- | --- |
| (none) | scheduled | midnight job, lease creation, invite acceptance, demo seed | system |
| scheduled, expired | sent | an attempt reaches `pending` | landlord "Cobrar ahora", tenant "Pagar", 08:07 job |
| sent | expired | the last pending attempt expires and none remain pending | expiry handler or midnight sweep |
| scheduled, sent, expired | late | midnight job when today > graceEndDate and the charge is unpaid | system |
| scheduled, sent, expired, late | paid (`paidVia: codi`) | a verified Pey payment webhook matched to the charge | Pey |
| scheduled, sent, expired, late | paid (`paidVia: declared`) | `declared.declare` | landlord |
| paid (declared) | previous computed status | `declared.undo` | landlord |

As built (milestone 3): `declared.declare` is refused with `YA_PAGADO` on any paid charge (CoDi® or already declared) and with `SOLICITUD_PENDIENTE` while any request (push or QR) is open, because that request could still be paid through CoDi®. `declared.undo` computes the status the way the midnight job would: `late` when graceEndDate < today and the tenant could have paid (lease active, due date not after its end date, account ACTIVE), else `expired` when the charge has a pending or expired attempt, else `scheduled`. A CoDi® payment that reaches a declared charge is stored as a hidden duplicate (the charge is already paid).

Additional rules:

- A charge is created only for a month whose due date falls between the lease's startDate and endDate (both inclusive).
- `leases.update` (rent, due day, account or end date) re-derives the current month's charge (amount, dueDate, graceEndDate) while it is scheduled or expired with no created or pending attempt; if the lease no longer covers the month the charge is deleted, and if it now does the charge is created.
- `leases.end` (and an end date set by `leases.update`) deletes the lease's charges due after the end date when they are scheduled or expired with no created or pending attempt, no payment and no declared payment.
- The midnight late sweep skips a charge whose lease is ended, whose dueDate is after the lease's endDate, or whose lease's bank account is not ACTIVE (the tenant could not pay).
- `late` is sticky. New attempts on a late charge do not change its status. The attempt's own state shows that a request is pending.
- `paid` is terminal for CoDi®. A second payment for a paid charge is stored in `payments` with `isDuplicate: true` and the charge does not change.
- Badge words: paid → "Pagado" (or "Pagado · sin CoDi®" when declared). scheduled, sent and expired → "Pendiente". late → "Atrasado".

### Payment attempt

| From | To | Trigger |
| --- | --- | --- |
| (none) | created | public mutation (`cobrarAhora`, `pagarPush`; `tenantPage.pagarPush` and `tenantPage.pagarQr` in milestone 3) or the 08:07 job. The row is inserted before Pey is called. |
| created | failed | a guard refused it, or Pey returned 4xx/5xx (`failureCode` = guard code or Pey `error.type`) |
| created | pending | Pey returned 200 (push) or 201 (QR). The ids are stored and `expiresAt` = now + expirationSeconds. |
| created | expired | stuck for more than 5 minutes (the action crashed). Midnight sweep. |
| pending | paid | webhook matched and the charge marked paid (not on an underpayment or a duplicate) |
| pending | expired | `expireAttempt` scheduled at `expiresAt` + 60 s, plus the midnight sweep. Pey sends no webhook for a rejected or expired request. |
| expired | paid | a webhook arrives late. The money is real, so the webhook always wins. |

`failed` and `paid` are terminal.

### Bank account

| From | To | Trigger |
| --- | --- | --- |
| (none) | REGISTERING | `bankAccounts.register`. The row is inserted, then the action is scheduled. |
| REGISTERING | PENDING (or whatever `codiStatus` Pey returned) | `POST /bank-account` returned 200 |
| REGISTERING | REGISTER_FAILED | Pey returned 4xx/5xx (for example `INVALID_CLABE`), the call threw, or the row is older than 10 minutes with no `peyBankAccountId` (the 10-minute sweep `bankAccounts.failStuckRegistering`, also run before each poll, fails it with `REGISTER_TIMEOUT`). The landlord can retry, which creates a new row. |
| PENDING | PROCESSING, ACTIVE, ERROR | 3-hourly poll (`GET /bank-account/:id`) |
| PENDING, PROCESSING | ACTIVE | `bank.account.updated` webhook, or the poll |
| PENDING, PROCESSING, ACTIVE | ERROR | `bank.account.updated` with `codiStatus: ERROR`, or the poll (live ACTIVE accounts used by an active lease are rechecked) |
| ERROR, REGISTER_FAILED | (terminal) | the landlord registers again |

`bankAccounts.listMine` never returns `errorMessage`; Pey's raw error text stays on the server and the app explains each status in Spanish, using `failureCode` (section 8) to tell a rejected CLABE from a call that got no answer.

Every rule reads the effective status (`accountStatus`): a `mode: "fake"` row on a deployment with `PEY_MODE=live` is ERROR (`failureCode: "MODO_PRUEBA"`), so leases can't use it, requests are refused with `CUENTA_NO_VALIDA`, the late sweep skips its charges, and the landlord can add the same CLABE again live.

One person can't add a CLABE they already have unless every earlier copy is REGISTER_FAILED or ERROR (`CLABE_REPETIDA`). On a live account, Pey's test CLABE can only back a lease whose rent is 1 centavo (`CLABE_DE_PRUEBA` from `leases.create`, `leases.update` and `invites.accept`); fake accounts skip the rule, like the request guards.

Pey says activation takes up to 5 business days. The test CLABE activates immediately (https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key).

### Share link (lender)

| From | To | Trigger |
| --- | --- | --- |
| (none) | active | `shareLinks.create` with `consent: true` (tenant) |
| active | expired | computed when read: now ≥ expiresAt (30 days). Nothing is written. |
| active | revoked | `shareLinks.revoke` (tenant) |

Expired and revoked links render a neutral "Este enlace ya no está disponible" page with a generic link preview.

### Tenant link

| From | To | Trigger |
| --- | --- | --- |
| (none) | active | lease creation |
| active | revoked, and a new active link is created in the same mutation | "Generar nuevo enlace" (landlord) |
| active | revoked | the lease ends (`leases.end` with an end date today or earlier, or the midnight job passing a future end date) |

Revocation is per lease: a tenant's links for their other leases stay valid.

As built (milestone 3): `tenantLinks.regenerate` also works on an ended lease, so the landlord can give the tenant a page to pay the charges the lease covered (due on or before its end date, decided 2026-11-20). Ending the lease still revokes the open link.

### Invite

| From | To | Trigger |
| --- | --- | --- |
| (none) | pending | `invites.create` (tenant) |
| pending | accepted | `invites.accept` by a signed-in user whose phone = landlordPhone. In the same mutation it creates the unit, tenant, lease, tenant_link and the first charge. |
| pending | declined | `invites.decline` (landlord) |
| pending | revoked | `invites.revoke` (tenant) |
| pending | expired | computed when read after 14 days. The midnight job also writes it. |

---

## 4. Pey integration

All calls live in `convex/pey/` as internal actions. Base URL `https://api.pey.mx`, header `Authorization: Bearer <PEY_API_KEY>`. Pey has no sandbox yet ("Pruebas: Próximamente", https://docs.pey.mx/), so dev runs a fake Pey (described below), and live tests use real banks at 0.01 pesos.

### Calls

**Register Bank Account**: `POST /bank-account` (https://docs.pey.mx/docs/api/register-bank-account)

- Sent: `alias`, `name` (holder's legal name), `clabe` (18 digits, valid check digit, CoDi®-enabled bank), `entity` (PERSON or BUSINESS).
- Stored from the response: `id` → `peyBankAccountId`, `codiStatus` → `status`.
- Before calling, validate the CLABE check digit locally so obvious typos never reach Pey.

**Get Bank Account**: `GET /bank-account/:id` (https://docs.pey.mx/docs/api/get-bank-account)

- Stored: `codiStatus`, `errorMessage`, `lastCheckedAt`.
- A 404 (`BANK_ACCOUNT_NOT_FOUND`) means the account belongs to another key. Set status ERROR with that message.

**Create Push Notification**: `POST /codi/pn` (https://docs.pey.mx/docs/api/create-push-notification)

- Sent:
  - `amount` (pesos, > 0);
  - `phoneNumber` (10 digits);
  - `concept` (for example "Renta nov 2026 Depto 3", kept to 40 characters or fewer);
  - `expiration` (seconds, at least 360; the default is 360);
  - `numRef` (the charge's numRef);
  - `bankAccountId` (the lease's `peyBankAccountId`, which must be ACTIVE);
  - `metadata` `{ chargeId, attemptId, env }` (scalar values only).
- Stored: `transactionId` → `peyTransactionId`, `codiId` → `peyCodiId`.

**Create QR**: `POST /codi/qr` (https://docs.pey.mx/docs/api/create-qr)

- Sent: `amount`, `concept`, `expiration: 600` (10 minutes, as decided), `numRef`, `bankAccountId`, `metadata`, and `generateImage: false`. Clients draw the QR from `qrString`, which is faster according to Pey's docs.
- Stored: `id` → `peyQrId`, `qrString`.

Errors on every call: the body is `{ error: { message, type, requestId } }`. Store `type` → `failureCode` and `requestId` → `peyRequestId`. A 503 (`SERVICE_UNAVAILABLE`) marks the attempt failed with a message the UI can show ("CoDi® no disponible, intenta de nuevo"). There is no automatic retry, because a retry could send a second push.

Optional reconciliation: `GET /transaction/:id` returns `status` PENDING/PAID and `amountBreakdown`. It is not needed for the core flow. It could be used later for a manual "verificar pago" tool.

### Order of operations for a payment request
1. A public mutation authorizes the caller, runs the in-transaction guards, inserts a `created` attempt and calls `ctx.scheduler.runAfter(0, internal.pey.actions.sendPush | createQr, { attemptId })`. The 08:07 job does the same through the shared helper `requestPayment` in `convex/lib/payments.ts`.
2. The action reads everything in one query (`internal.pey.attempts.loadForSend`). For a live account it first calls `GET /bank-account/:id` (decided 2026-11-20): if Pey says the account is not ACTIVE (or answers 404), the status is written through `internal.bankAccounts.applyStatus` and the attempt is failed with `GUARD_ACCOUNT_NOT_ACTIVE` without calling createPush/createQr; any other error from that call fails the attempt with its code (503 → `SERVICE_UNAVAILABLE`). Fake accounts skip this call. It then runs the guards again (defense in depth) through `guardedCreatePush` / `guardedCreateQr`, calls Pey (live) or the fake, and then runs `internal.pey.attempts.markPending` or `markFailed`. Both no-op unless the attempt is still `created`.
3. `markPending` stores the Pey ids (and `qrString`), sets `sentAt` and `expiresAt = now + expirationSeconds × 1000`, moves the charge from scheduled or expired to `sent` (late stays late) and schedules `expireAttempt` at `expiresAt + 60 s`.
4. Clients subscribed to `charges.*` and `attempts.get` update live. The QR appears as soon as `qrString` is set, and the row turns green when the charge becomes `paid`.

Request details (as built in milestone 2):
- `concept` is "Renta <mes> <año> <propiedad>", with the Spanish three-letter month in lowercase (for example "Renta nov 2026 Depto 3"), cut to 40 characters. An extra puts its label first instead of "Renta" ("Agua nov 2026 Depto 3"), from `conceptForCharge`.
- Push `expiration` comes from `PEY_PUSH_EXPIRATION_SECONDS` (600 when unset or below 360). QR `expiration` is 600.
- `metadata` is `{ chargeId, attemptId, env }`.
- A Pey error stores `failureCode` = Pey's `error.type`, except that any HTTP 503 is stored as `SERVICE_UNAVAILABLE`. Other codes the client can produce: `NETWORK_ERROR` (the request never got an answer) and `PEY_NOT_CONFIGURED` (a live account while the deployment has no live key). There is no automatic retry.
- `failureMessage` (Pey's raw text) stays on the server; `attempts.get` returns only `failureCode`.
- In fake mode with `FAKE_PEY_AUTOPAY_SECONDS` set, the action schedules `internal.devtools.autopay` that many seconds after `markPending`, which sends the same signed webhook as `devtools.simulatePayment` if the attempt is still pending.
### Webhook: `POST /pey/webhook` (Convex HTTP action, `convex/http.ts`)
Pey allows one webhook URL per API key (https://docs.pey.mx/docs/tutorials/getting-started/set-up-webhooks). The URL is `https://<deployment>.convex.site/pey/webhook`.

Verification follows Standard Webhooks (https://docs.pey.mx/docs/webhooks/introduction and https://github.com/standard-webhooks/standard-webhooks/blob/main/spec/standard-webhooks.md). It is implemented with Web Crypto, which is available in the default Convex runtime (https://docs.convex.dev/functions/runtimes):

1. Read the raw body with `await request.text()`. Never re-serialize parsed JSON before verifying.
2. Read the headers `webhook-id`, `webhook-timestamp` and `webhook-signature`. If any is missing, return 400.
3. Reject the request if |now − timestamp| > 300 s (replay protection).
4. Key = base64-decode(`PEY_WEBHOOK_SECRET` without the `whsec_` prefix). Expected = base64(HMAC-SHA256(key, `${id}.${timestamp}.${rawBody}`)).
5. `webhook-signature` is a space-separated list of `v1,<sig>` entries. Accept if any `v1` entry matches, using a constant-time comparison. Otherwise return 401 and log the failure, without storing it.
6. Parse the JSON and call one internal mutation, `pey.webhook.process({ webhookId, rawBody, simulated })`, which does all of the following in one transaction:
   - Event dedupe: if a `webhook_events` row with this `webhookId` exists, return `duplicate_event`.
   - `codi.pn.payment_received` and `codi.qr.payment_received` (https://docs.pey.mx/docs/webhooks/codi/pn, https://docs.pey.mx/docs/webhooks/codi/qr):
     - Transaction idempotency: if a `payments` row with `peyTransactionId = transactionId` exists, record the event as `duplicate_event` and stop. Each Pey transaction is handled exactly once.
     - Env check: if `metadata.externalMetadata.env` is present and differs from this deployment's `APP_ENV`, record `other_env` and stop. This only matters with a shared key (section 11).
     - Match by Pey id first. For push: `payment_attempts.by_pey_tx = transactionId`. For QR: `payment_attempts.by_pey_qr = codiQrId`.
     - numRef fallback: if there is no attempt match (for example the webhook beat `markPending`, or the id is missing), use `charges.by_num_ref = numRef`, and also require `bankAccountId` to match the charge's lease account when the payload has one. If more than one charge matches, choose the most recent unpaid one.
     - Cross-check `metadata.externalMetadata.attemptId` when present. A disagreement is logged but does not block the match.
     - Amount check: if `amount` is missing, not a number or rounds to 0 centavos or less, record `error` and stop. Nothing is inserted or marked paid.
     - Insert the `payments` row with `amountCentavos = Math.round(amount * 100)`.
     - If a charge was found and it is unpaid and amount ≥ `charge.amountCentavos`: set it `paid` (`paidVia: codi`, `paidAt`, `paidDate`, `daysLate`, `paidPaymentId`) and set the attempt to `paid`.
     - If the charge is already paid: `isDuplicate: true` (hidden). Covers a QR paid twice, or a push and a QR both paid.
     - If the amount is lower: `amountMismatch: true`, neither the charge nor the attempt is marked paid, outcome `matched`.
     - No match: outcome `unmatched`.
   - `bank.account.updated` (https://docs.pey.mx/docs/webhooks/bank-account/updated): look up `bank_accounts.by_pey_id = bankAccountId`. `codiStatus: ACTIVE` sets a PENDING or PROCESSING row `ACTIVE` with `activatedAt`; `codiStatus: ERROR` sets a PENDING, PROCESSING or ACTIVE row `ERROR`.
   - Any other `type`: outcome `ignored`.
7. Return 200 for every verified event, including duplicates, unmatched and ignored events, so Pey does not retry forever. Return 500 only on an unexpected exception, so that Pey can retry (whether Pey retries is not documented; see section 13).

### Fake-Pey mode (dev default)
- `PEY_MODE` = `fake` | `live`. If it is unset, the mode is `fake`. Prod must set `live` explicitly. Live mode with no `PEY_API_KEY` fails closed: the attempt is failed with `PEY_NOT_CONFIGURED`.
- `convex/pey/fake.ts` implements the same interface as `convex/pey/live.ts` (`registerBankAccount`, `getBankAccount`, `createPush`, `createQr`). It returns ULID-shaped ids prefixed `fake_` and a `qrString` in Pey's format with a fake IDC.
- Simulated webhooks are real HTTP requests to `${CONVEX_SITE_URL}/pey/webhook` (`CONVEX_SITE_URL` is a built-in Convex variable, see https://docs.convex.dev/production/environment-variables), signed with the deployment's `PEY_WEBHOOK_SECRET` and with the documented payloads. They go through the same verifier and processor as real ones.
- Triggers for simulated webhooks:
  - Bank accounts become ACTIVE 30 s after registration.
  - Payments happen only when `devtools.simulatePayment({ sessionToken, attemptId })` is called. It is public, but it throws unless `PEY_MODE=fake`, and the iOS app shows it as a "Simular pago" button while `auth.me` returns `fakePey: true`.
  - Optional `FAKE_PEY_AUTOPAY_SECONDS` pays every pending fake attempt automatically N seconds after it becomes pending (`internal.devtools.autopay`).
  - The app shows a "Simular pago" button on pending requests while `auth.me` returns `fakePey: true` (decided 2026-11-20), not only in Debug builds.
- In vitest, the same fake is used and `t.fetch("/pey/webhook", …)` posts the signed payloads (https://docs.convex.dev/testing/convex-test).
- Implementation notes (milestone 1):
  - Simulated events use a `webhook-id` starting with `msg_fake_`. The id is covered by the signature, so `webhook_events.simulated` is derived from it.
  - `internal.pey.fake.deliverWebhook` throws unless `PEY_MODE` is `fake`, so a deployment holding the live secret can never sign a simulated payment.
  - The fake `getBankAccount` is stateless: it reads the registration time from the ULID timestamp inside the `fake_` id and answers ACTIVE once 30 s have passed, so the 3-hourly poll also works in fake mode.
  - The client is chosen per row: rows registered in fake mode keep using the fake; rows registered in live mode use the live client only while `PEY_MODE=live` and `PEY_API_KEY` are both set, and fail with `PEY_NOT_CONFIGURED` otherwise.
  - Payment requests go through `guardedCreatePush` / `guardedCreateQr` in `convex/pey/client.ts`, which run `assertSendable` and derive the peso amount and the phone from the guarded input.
- HTTP status codes of `/pey/webhook`: 400 for missing headers or a verified body that is not JSON, 401 for a bad or stale signature (more than 300 s off), 500 when `PEY_WEBHOOK_SECRET` is unset or processing throws, 200 with `{ outcome }` otherwise.

### Money-safety guards (`convex/pey/guards.ts`)
A single pure function, `assertSendable({ kind, live, amountCentavos, phone?, bankAccount, lease, charge, hasPendingAttemptOfKind, oneCentavoOnly, allowList })`, returns `ok` or a failure code. It runs in the public mutation and again in the action, right before `fetch`. Nothing can call Pey's payment endpoints without passing through it.

`live` is true when the request goes to live Pey, that is when the lease's bank account row has `mode: "live"` (decided 2026-11-20). Fake Pey cannot move money, and on dev every rent is real-sized (for example $12,500), so the rules that only protect real money apply to live requests only. The others always apply.

| Code | Applies to | Rule |
| --- | --- | --- |
| `GUARD_AMOUNT_INVALID` | all | amount must be an integer > 0 |
| `GUARD_OVER_CAP` | live only | amount > 10,000 centavos ($100 MXN). This is a hard-coded constant, not an environment variable. |
| `GUARD_TEST_CLABE_AMOUNT` | live only | the bank account is Pey's test CLABE `012180015826225713` and amount ≠ 1 centavo. Payments to that account are not refunded and go to Pey's founder (https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key). |
| `GUARD_ONE_CENTAVO_ONLY` | live only | `PEY_ONE_CENTAVO_ONLY` is not `"false"` and amount ≠ 1. The default is true on both deployments for the whole hackathon, because agent tests, checkpoint payments and the stage payment are all 0.01. |
| `GUARD_PHONE_NOT_ALLOWED` | push: missing phone always; allow-list live only | the push has no phone, or (live) the phone is not in `allowed_phones`. An empty table means every live push is refused. |
| `GUARD_ACCOUNT_NOT_ACTIVE` | all | the bank account status ≠ ACTIVE (for live accounts, also as Pey reports it right before the request) |
| `GUARD_ACCOUNT_NOT_OWNED` | all | the bank account's landlord ≠ the lease's landlord |
| `GUARD_CHARGE_PAID` | all | the charge is already paid. Prevents asking for money twice. |
| `GUARD_PENDING_EXISTS` | all | an open attempt of the same kind already exists for this charge (`created`, or `pending` with `expiresAt` in the future). For QR, `cobrarAhora` returns the open attempt instead of failing. |

In fake mode the account, charge and pending guards still run, and `convex/pey/guards.test.ts` proves both that live requests are refused by every rule and that a fake $12,500 request passes.

Mutation-time refusals are thrown as app errors: `GUARD_CHARGE_PAID` → `YA_PAGADO`, `GUARD_ACCOUNT_NOT_ACTIVE` / `GUARD_ACCOUNT_NOT_OWNED` → `CUENTA_NO_VALIDA`, `GUARD_PENDING_EXISTS` → `SOLICITUD_PENDIENTE`, `GUARD_PHONE_NOT_ALLOWED` → `CELULAR_NO_PERMITIDO`, the amount guards → `MONTO_NO_PERMITIDO`. Refusals in the action, and refusals of the 08:07 job, are stored on the attempt as `failureCode` (the `GUARD_*` code).
### Polling pending bank accounts
A cron runs every 3 hours: `internal.bankAccounts.pollPending`, an internal action. It first fails REGISTERING rows older than 10 minutes that never got a `peyBankAccountId`. It then reads accounts in PENDING or PROCESSING (index `by_status`), plus live-mode ACTIVE accounts that an active lease uses (each once), calls `GET /bank-account/:id` for each, and writes the result through `internal.bankAccounts.applyStatus`, where an ACTIVE row can only move to ERROR. It is the main way to see an ERROR, because Pey documents the webhook only for ACTIVE; an ERROR webhook is still honored if one arrives.

---

## 5. Scheduled jobs (`convex/crons.ts`)

Convex `crons.cron()` uses UTC (https://docs.convex.dev/scheduling/cron-jobs). Mexico City = UTC-6, with no DST.

| Job | Mexico City time | UTC cron | Function |
| --- | --- | --- | --- |
| Midnight | 00:01 daily | `"1 6 * * *"` | `internal.jobs.midnight` (mutation) |
| Morning pushes | 08:07 daily | `"7 14 * * *"` | `internal.jobs.morningPushes` (mutation) |
| Due tomorrow (Avisos) | 09:00 daily | `"0 15 * * *"` | `internal.jobs.dueTomorrowReminders` (mutation): "Renta por vencer" to the tenant of each unpaid charge due tomorrow |
| Bank account poll | every 3 h | `"17 */3 * * *"` | `internal.bankAccounts.pollPending` (action) |
| Stuck CLABE registrations | every 10 min | `"*/10 * * * *"` | `internal.bankAccounts.failStuckRegistering` (mutation): REGISTERING rows older than 10 minutes with no Pey id become REGISTER_FAILED. The `by_status` index read is almost always empty. |

Midnight runs at 00:01 rather than 00:00 because Convex discourages schedules at the top of the hour. One minute does not change the date logic.

**`jobs.midnight`** computes `today` from `Date.now()`, which is never cached across runs, and is safe to re-run on the same day:

1. Upsert `app_state.today`.
2. Each active lease whose endDate is before today becomes `ended` and its open tenant link is revoked. For each other active lease whose current month's due date falls between startDate and endDate: if `charges.by_lease_period` has no row for this `YYYY-MM`, insert a `scheduled` charge with a new numRef. Running twice inserts nothing new.
3. Charges in scheduled, sent or expired with `graceEndDate < today` become `late`, except when the lease is ended, the dueDate is after the lease's endDate, or the lease's bank account is not ACTIVE (effective status, so a fake account on a live deployment counts as not ACTIVE). Re-running finds none. Skipping only changes the charge's status and badge ("Pendiente" instead of "Atrasado"): the score still counts an unpaid month as 15 days late once grace ends (decisions, "Milestone 3 rules"). When the account is ACTIVE again (or the lease moves to an ACTIVE account) the next run marks the still-unpaid charges late.
4. Attempts that are `pending` with `expiresAt < now`, or `created` and older than 5 minutes, become `expired`. The charge moves to `expired` when it has no pending attempts and is not late.
5. Pending invites past `expiresAt` become `expired`.

Each charge step 3 marks late also queues "Renta atrasada" for its tenant and landlord, delivered at 09:00 Mexico City the same day (`deliverAt`), and dropped if the charge is paid by then.

If the number of leases ever exceeds what fits in one mutation, step 2 fans out with `ctx.scheduler.runAfter(0, internal.jobs.ensureLeaseCharge, { leaseId })`. This is not needed for the hackathon.

**`jobs.morningPushes`** sends each push at most once per charge and kind:

- Due push: charges with `dueDate == today`, status in scheduled or expired, and no `autoDuePushAt`.
- The demo live charge (`demoLive`) is never pushed by this job, so a pending request can't take the payment before the demo is recorded.
- Reminder push: charges with `dueDate == today − 3 days` (the last day of grace), status not paid, and no `autoReminderPushAt`.
- Skipped without a claim: the lease is not active or its bank account is not ACTIVE (a run later the same day can still send once the account is ACTIVE again).
- Skipped with a claim: a push is already open for the charge (`created`, or `pending` and unexpired).
- For each other one, in the same mutation: set the claim marker, insert a `created` attempt (`cron_due` or `cron_reminder`, to the tenant row's phone) and schedule `sendPush`. Because the claim is written in the same transaction that schedules the send, a re-run or overlap cannot send twice. A guard refusal, for example a live push to a phone not on the allow-list, is recorded as a `failed` attempt with the `GUARD_*` code and nothing is sent.
- Returns `{ today, dueCandidates, reminderCandidates, sent, refused, skipped }`.
**Per-attempt expiry**: `internal.jobs.expireAttempt({ attemptId })` is scheduled with `runAt(expiresAt + 60s)`. It does nothing if the attempt is no longer pending.

### Avisos (APNs)

App notifications through Apple Push Notification service, separate from Pey's CoDi® push requests (decisions, "Avisos").

- **Events** (`convex/lib/notifications.ts`): "Pago recibido" to the landlord when the webhook pays a charge with CoDi® (declared payments send nothing); "Renta por vencer" to the tenant at 09:00 the day before the due date (`jobs.dueTomorrowReminders`, skipped for paid charges, inactive or ended leases and a due date after the lease's end); "Renta atrasada" to both when `jobs.midnight` marks a charge late, delivered at 09:00; "Nuevo cobro" to the tenant from `charges.createExtra`. Extras use their name ("Cobro por vencer", "Cobro atrasado"). Only a tenant row linked to an account can be told.
- **Queue**: `queueNotification` runs inside the mutation that caused the event. It records nothing when the person has no device, and nothing when `notifications.by_kind_charge_user` already has that kind, charge and person, so each is sent at most once. Otherwise it inserts a `queued` row and schedules `internal.push.deliver` (`runAfter(0)`, or `runAt(deliverAt)`); nothing is sent inside the mutation.
- **Delivery** (`internal.push.deliver`, an action, with `convex/lib/apns.ts`): loads the row and the person's tokens of the server's APNs environment, marks it `skipped` when it went stale (a reminder or late notice for a charge paid meanwhile) or there are no tokens, and otherwise sends. Without APNs settings it records `fake` and sends nothing (the dev default and every test). With them it calls `internal.apns.send` (`convex/apns.ts`, a `"use node"` action): one HTTP/2 POST per token to `api.sandbox.push.apple.com` or `api.push.apple.com` (`APNS_ENV`), with `apns-topic` = `APNS_BUNDLE_ID`, `apns-push-type: alert`, `apns-priority: 10` and an ES256 provider JWT (key id, team id, `iat`) signed with the `.p8` key through `node:crypto` and reused for 50 minutes. The payload is `{ aps: { alert: { title, body }, sound: "default" }, kind, chargeId?, role? }`; the app routes a tap with `kind`, `chargeId` and `role`. The row ends `sent` (at least one token accepted, with `sentCount`) or `failed` (with APNs' reason in `detail`). A 410, or a 400 `BadDeviceToken` or `Unregistered`, deletes that token.
- **Tokens**: the app registers after sign-in and whenever iOS hands it a token (`push.register`, with the environment of its build: Debug signs `aps-environment` development, Release production), and unregisters before "Cerrar sesión". A token of the other environment is kept but not sent to.

---

## 6. Auth and access

### Phone + SMS code
One flow for new and returning people (`convex/auth.ts`, `convex/lib/smsCode.ts`):

- `auth.requestCode({ phone })`: the phone must reduce to a 10-digit national number (see Phones above). It issues a 6-digit code and returns `{ isNewUser, resendAfterMs, demoCode? }`. A second request within 30 s reuses the open code instead of issuing another; a later one replaces it (the old one gets `usedAt`). At most 5 codes per phone per hour (`DEMASIADOS_CODIGOS`).
- `auth.verifyCode({ phone, code })` **never throws for a wrong code**, so the attempt counter is committed. It checks the phone's latest code and returns one of:
  - `{ ok: true, status: "signedIn", sessionToken, user }` for a phone with an account;
  - `{ ok: true, status: "needsName", signupToken }` for a new phone (the token is 32 random bytes; only its hash is stored);
  - `{ ok: false, reason: "CODIGO_INCORRECTO", attemptsLeft }`;
  - `{ ok: false, reason: "CODIGO_VENCIDO" }` when there is no open code: none requested, expired (10 min), already used, replaced, or burned by 5 wrong tries.
- `auth.completeSignUp({ signupToken, name })`: within 30 minutes of verification and once only. It creates the user, links any `tenants` rows with that phone (sets `userId`) and returns `{ sessionToken, user }`.
- **SMS modes** (`SMS_MODE`): `static` (the default, used for the demo) sends nothing, always issues `SMS_STATIC_CODE` (default `123456`) and returns it as `demoCode` (the app does not show it; the code is published on rentacuenta.com and in the submission). `live` is the production intent; no SMS provider is wired up yet, so `requestCode` refuses with `SMS_NO_DISPONIBLE` until one is. With `APP_ENV=prod` the mode is always `live`, whatever `SMS_MODE` says, so prod never accepts the static code or returns `demoCode`. In static mode anyone who knows a phone number can sign in as that person, so static mode is for the demo deployment only.
- Codes are stored as SHA-256 of `PIN_PEPPER:sms:phone:code` and compared in constant time. The pepper keeps a database export from revealing codes; with 10^6 codes, 5 tries per code and 5 codes per hour, guessing stays impractical.
- `isNewUser` tells anyone whether a phone has an account. That is accepted for now, as most SMS sign-in flows do the same. The app's "Iniciar sesión" uses it to stop at the phone step ("No hay una cuenta con este celular.", then "Crear cuenta"); the code has already been issued by then, and in live mode that SMS is sent.
- `auth.demoAccounts({})` (query, no session): the seeded demo cast for the app's one-tap "¿Con qué cuenta entras?" picker. It returns `[]` unless the SMS mode is `static`, so never in prod (always `live`) or with `SMS_MODE=live`. In static mode it lists only users with `seeded: true` (index `by_seeded`), never a real sign-up: `Array<{ name, phone, role: "arrendador" | "inquilino" | "sin_rentas", detail }>`, landlords first (any active lease they collect), then tenants (an active lease on a tenant row linked to them), then the rest, each group in seed order (Carlos, then Ana first). `detail` is ready to show: "Arrendador · 5 rentas", "Inquilina · Depto 3" (several units joined with ", "), or "Sin rentas". The role word follows the cast's gender (`convex/lib/demoCast.ts`; the database has none), "Inquilino" for anyone outside it. The app taps through `requestCode` and `verifyCode` with the returned `demoCode`; there is no separate sign-in path.

### Session tokens
- 32 random bytes, base64url, returned once. The database stores the SHA-256 hash (`sessions.tokenHash`). The session lasts 180 days from its last use (sliding): a use more than a day after the last renewal sets `expiresAt = now + 180 days`, so a daily user writes the session row at most once a day.
- Every public function takes `sessionToken` as an argument, including live subscriptions, so ConvexMobile passes it in `with:`. The helper `requireUser(ctx, sessionToken)` hashes the token, looks it up, checks `expiresAt` and returns the user or throws `NO_AUTORIZADO`. The iOS app answers that error by clearing the Keychain and showing login.
- Queries cannot write, so the session is renewed only by mutations: every `requireUserForWrite`, and `auth.renewSession({ sessionToken })`, which the app calls on launch and when it returns to the foreground so a person who only reads stays signed in.

### Error codes
Thrown errors are `ConvexError` with a plain string code (`convex/lib/errors.ts`). Results that must commit a write (`auth.verifyCode`) return `{ ok: false, reason }` instead of throwing.

| Code | Meaning |
| --- | --- |
| `NO_AUTORIZADO` | missing, unknown or expired session. Clients sign out. |
| `NO_ENCONTRADO` | the resource does not exist **or belongs to someone else**. Using `NO_AUTORIZADO` here would sign the user out, and a distinct code would reveal that the id exists. |
| `DATOS_INVALIDOS` | generic validation failure (empty name, bad date, rent not a positive integer, due day outside 1-31, ...) |
| `TELEFONO_INVALIDO`, `TELEFONO_REGISTRADO` | sign-in and tenant creation input checks |
| `CODIGO_VENCIDO` | `completeSignUp` with an unknown, expired or used sign-up token |
| `DEMASIADOS_CODIGOS` | more than 5 codes for one phone in an hour |
| `SMS_NO_DISPONIBLE` | `SMS_MODE=live` with no SMS provider wired up yet |
| `CLABE_INVALIDA` | not 18 digits or wrong check digit (checked before anything is stored) |
| `CLABE_REPETIDA` | `bankAccounts.register` with a CLABE the caller already has in any status but REGISTER_FAILED or ERROR (spaces ignored). Another person may add the same CLABE. |
| `CLABE_DE_PRUEBA` | `leases.create`, `leases.update` or `invites.accept` would put a rent other than 1 centavo on a live account with Pey's test CLABE (it only accepts 0.01 pesos) |
| `CUENTA_NO_VALIDA` | a lease points at a bank account in `REGISTER_FAILED` or `ERROR` (effective status: a fake account on a live deployment counts as ERROR) |
| `INQUILINO_EXISTE` | the landlord already has a tenant with that phone |
| `TELEFONO_PROPIO` | the landlord adds their own phone as a tenant (the app catches it on the celular step) |
| `UNIDAD_OCUPADA` | the unit already has an active lease (create lease, archive unit) |
| `SOLO_MODO_FAKE` | a `devtools.*` call outside fake mode |
| `YA_PAGADO` | `cobrarAhora` / `pagarPush` on a paid charge |
| `SOLICITUD_PENDIENTE` | a push is already open (created, or pending and unexpired) for the charge |
| `CELULAR_NO_PERMITIDO` | live push to a phone that is not on the allow-list |
| `MONTO_NO_PERMITIDO` | live request refused by an amount guard (over $100, one-centavo mode, test CLABE, invalid amount) |
| `RENTA_TERMINADA` | the lease is not active (`cobrarAhora`), or ended before the charge's due date (`pagarPush`, `tenantPage.pagarPush`, `tenantPage.pagarQr`) |
| `CONSENTIMIENTO_REQUERIDO` | `shareLinks.create` without `consent: true` |
| `SIN_HISTORIAL` | `shareLinks.create` while no month counts toward the score yet (nothing to show a lender) |
| `NO_DECLARADO` | `declared.undo` on a charge that is not paid with `paidVia: "declared"` |
| `INVITACION_NO_DISPONIBLE` | `invites.accept`, `decline` or `revoke` on an invite that is no longer pending (accepted, declined, revoked or expired) |

`CUENTA_NO_VALIDA` is also thrown by `cobrarAhora` and `pagarPush` when the lease's account is not ACTIVE or not the landlord's.
- `auth.logOut` deletes the session row.

### URL tokens
These are 16 random bytes, base64url (128 bits), stored raw and looked up by index.

| Token | Lifetime | Created by | Revoked by |
| --- | --- | --- | --- |
| Tenant web `/t/<token>` | until regenerated or the lease ends | lease creation | landlord "Generar nuevo enlace" (`tenantLinks.regenerate`), or the lease ending |
| Lender share `/r/<token>` | 30 days | tenant, with consent each time (`shareLinks.create({ consent: true })`) | tenant (`shareLinks.revoke`) |
| Invite `/i/<token>` | 14 days | tenant (`invites.create`) | tenant (`invites.revoke`) |

Random bytes come from `crypto.getRandomValues`, which works inside mutations (verified on day 1, section 13), so no fallback is needed.

### Authorization rules
| Function group | Rule |
| --- | --- |
| landlord functions (units, tenants, leases, bank accounts, charges for Cobros, cobrarAhora, declared, tenantLinks.regenerate) | `requireUser` and `resource.landlordId == user._id` |
| tenant functions (myRent, pagarPush, score, shareLinks, invites.create/revoke, receipts) | `requireUser`, plus a `tenants` row with `userId == user._id` linked to the lease or charge |
| `pagarPush` | the push goes only to the phone of the tenant row (the tenant's own phone). It never takes a phone argument. |
| `invites.accept/decline` | `user.phone == invite.landlordPhone` and status pending |
| web `/t` functions | the token must be valid and not revoked. They return the projection for that one lease only. |
| web `/r` functions | the token must be valid, not revoked and not expired. Each view increments `viewCount` through a separate mutation called from the page. |
| `devtools.*` | `PEY_MODE == "fake"`, otherwise throw |
| internal functions | not callable from clients (https://docs.convex.dev/functions/internal-functions) |

### Privacy rules (enforced in the projections and tested)
- The score is computed only in `score.mine` (tenant), `reports.byToken` and `reports.sample`; `shareLinks.create` (tenant) also computes it, only to refuse a link while no month counts. The database loader is `convex/lib/tenantScore.ts`. No landlord query and no `/t` query imports `lib/score.ts` or `lib/tenantScore.ts`, directly or through another module (`convex/privacy.test.ts` walks the import graph). The tenant web page does not show the score either, because the landlord holds that link.
- The lender report projection contains:
  - the tenant's display name;
  - the score, tier and component breakdown;
  - the number of months counted;
  - per month: period, due date, paid date, on time or not, days late, and the amount;
  - the "Verificado con CoDi®" note and the generation date.
- The lender report leaves out phones, the landlord's name, CLABE and bank, the unit address, declared payments (and declared months), seeded/demo flags, payment ids and tracking keys.
- Receipts include the text "Este recibo no es un comprobante fiscal (CFDI)."
- `auth.demoAccounts` lists names and celulares without a session, so it answers only in static SMS mode (never in prod), where anyone who knows a demo phone can already sign in with the fixed code, and only for `seeded` users. Real accounts are never listed in any mode (`convex/auth.test.ts`, "demo accounts").

---

## 7. Rent score

Pure function `computeScore(charges, today)` in `convex/lib/score.ts`. It has no I/O, so vitest tests it directly and every caller shares it.

### Definitions
- **Inputs**: all charges for leases whose `tenants.userId` is the tenant user, across landlords.
- **Counted month**: a charge that is either
  - (a) paid via CoDi®, or
  - (b) unpaid with `today > graceEndDate`.
  Whichever happens first applies. Charges paid via `declared` are left out entirely (neither on time nor late). Duplicate payments have no effect.
- **On time**: paid via CoDi® with `paidDate ≤ graceEndDate` (due date + 3 days).
- **Days late** for a counted month: `min(15, max(0, paidDate − dueDate))` in calendar days. An unpaid counted month counts as 15. Days are counted from the due day, not from the end of grace.
- `N` = counted months. `O` = on-time months. `S` = current streak: consecutive on-time counted months, newest first, stopping at the first counted month that is not on time. `L` = sum of days late.

### Formula
```
onTime  = 40 × O / N
history = 30 × min(N, 24) / 24
streak  = 20 × min(S, 12) / 12
avgLate = 10 × max(0, 1 − (L / N) / 15)
score   = round1(onTime + history + streak + avgLate)   // round half up to 1 decimal
tier    = N < 3 or score < 60 → "En construcción"; score ≥ 80 → "Excelente"; else "Bueno"
```
When N = 0, the score is null and the tier is "En construcción". The function returns each component, so the app and the report can explain the score ("40 puntos por pagar a tiempo…").

### Demo seed (Ana López, landlord Carlos Ramírez, rent $12,500 MXN)
Demo month M with due date = demo day. The reset takes `demoDate` and sets `dueDay` to its day of the month.

| Months | Seeded data |
| --- | --- |
| M-12 | paid via CoDi® (seeded) **4 days after the due date**. That is past grace, so it is late, with days late = 4. |
| M-11 … M-1 (11 months) | paid via CoDi® (seeded) **on the due date**: on time, days late = 0 |
| M (live) | `scheduled`, amount 1 centavo (`demoLive`), due today. It is not counted before payment because grace has not ended. In fake mode (dev) it carries the full rent instead (see "Demo data as built" below). |

Before the live payment: N = 12, O = 11, S = 11, L = 4.
- onTime = 40 × 11/12 = 36.6667
- history = 30 × 12/24 = 15.0000
- streak = 20 × 11/12 = 18.3333
- avgLate = 10 × (1 − (4/12)/15) = 10 × (1 − 4/180) = 9.7778
- total = 79.7778 → **79.8, Bueno**

After the live payment is made on stage on the due date: N = 13, O = 12, S = 12, L = 4.
- onTime = 40 × 12/13 = 36.9231
- history = 30 × 13/24 = 16.2500
- streak = 20 × 12/12 = 20.0000
- avgLate = 10 × (1 − 4/195) = 9.7949
- total = 82.9679 → **83.0, Excelente**

These numbers were checked with a throwaway calculation using exact fractions. Two things matter on stage:

- The live payment must happen on the due date itself. If it is paid one day later (still inside grace), L = 5 and the score is 82.9.
- The rounding step is required. No seed under these rules produces exactly 79.8 and exactly 83.0 without rounding.

`/r/ejemplo` shows the post-payment state (13 months, 83.0) through `reports.sample`, which builds the same fixture in memory and runs `computeScore`. A test asserts 79.8 and 83.0.

### History and next step (2026-11-21)
`score.mine` adds two things the Puntaje tab shows, both computed by calling `computeScore` again, never by repeating the formula: `history`, the score after each period with a counted month (`scoreHistory`), and `nextStep`, what the next month to pay would make the score if paid on time or not at all (`nextChargeFor` picks the month, `scoreOutlook` runs the score). Shapes in section 8 ("Milestone 3 API shapes"). On the demo day Ana's history ends at 79.8 (12 points, the first 8.6: one month, 4 days late) and her next step is November, due today: 83.0 Excelente if paid today, 59.1 En construcción if it goes unpaid past the 24th (N 13, O 11, S 0, L 19). After the live payment the history ends at 83.0 and the next step is December.

#### Demo data as built (`convex/demo.ts`, 2026-11-20)
`internal.demo.seed({ demoDate?, anaPhone? })` and `internal.demo.reset({ demoDate?, anaPhone? })` are internal mutations (run them with `npx convex run demo:seed '{}'`). `anaPhone` puts the tenant iPhone's real CoDi®-registered celular on Ana's user and tenant rows, so a live push reaches a real bank app; it must not belong to a non-demo account. The demo date D defaults to the stored today; when `demoDate` is passed it is also written to `app_state.today`. Every account signs in with any SMS code accepted by static mode (`123456`).

| Role | Name | Celular | Unit | Rent | Pay day (dueDay) |
| --- | --- | --- | --- | --- | --- |
| Landlord | Carlos Ramírez | 5511110001 | | | |
| Tenant (star) | Ana López | 5522220002 | Depto 3 | $12,500 | d (the day of D) |
| Tenant | Luis Hernández | 5533330003 | Depto 1 | $9,800 | max(1, d − 5) |
| Tenant | María Fernández | 5533330004 | Depto 2 | $11,000 | min(d + 5, last day of D's month) |
| Tenant | Jorge Ruiz | 5533330005 | Casa Coyoacán | $15,000 | max(1, d − 6); 1 when d ≤ 4 |
| Tenant | Sofía Torres | 5533330006 | Local 2 | $8,500 | min(d + 2, last day of D's month) |

- Every tenant also has a user account, linked to the tenant row by phone, so each sees "Tu renta". Carlos has one bank account: alias "Cuenta de rentas", holder "Carlos Ramírez", CLABE `012180001234567899`, `status: ACTIVE`, `mode: "fake"`, and a `fake_` ULID id stamped a minute before the seed, so the fake client's poll keeps answering ACTIVE.
- All five leases are active, created by the landlord, and start on the 1st of the month 13 months before D, so every seeded charge falls inside its lease. Each lease gets a tenant link, as lease creation does.
- Scenarios on D:
  - Ana: as in the table above (M-12 paid 4 days late, M-11 … M-1 paid on the due date, M due today, `scheduled`, `demoLive`).
  - Luis: M-8 … M paid on time (on the due date or 1-2 days early); this month already "Pagado".
  - María: M-6 … M-1 paid, one of them 5 days late; this month "Pendiente", due later this month.
  - Jorge: 10 months paid, three of them past grace (6, 9 and 5 days late); this month past grace and unpaid, `late` ("Atrasado").
  - Sofía: M-7 … M-2 paid; M-1 unpaid and `late` (it is the row under "overdue" in Cobros); this month `scheduled`, not yet due.
- Nearest equivalents when D's day makes a scenario impossible: on the 1st Luis's pay day is today, paid today. On the last day of the month María and Sofía are due today. On the 1st-4th Jorge's pay day is the 1st, still inside grace this month, and his M-1 charge is the `late` one instead (so Cobros "overdue" lists both Jorge and Sofía).
- A status is computed from D: an unpaid charge is `late` when its graceEndDate is before D, otherwise `scheduled`.
- The demo live charge (`demoLive: true`) is 1 centavo when `PEY_MODE=live`, shown as "$0.01 (demo)", because the guards allow only 0.01 on live requests. In fake mode (dev) it is the full rent, $12,500, so the dev demo looks real; fake Pey moves no money and the live-only guards do not apply.
- Every paid seeded charge has `paidVia: "codi"`, `paidAt` (between 08:00 and 21:00 Mexico City time on `paidDate`), `paidDate`, `daysLate` and `paidPaymentId`, and a matching `payments` row with `type: "seed"`, `matchedBy: "none"`, `peyTransactionId` `seed_<ULID>`, a SPEI-style `trackingKey` (`MBAN0100` + paid date + 6 digits) and the account's `bankAccountPeyId`, so `receipts.get` works for them. There are no seeded attempts, so those receipts have no `codiFolio`. numRefs come from `nextNumRef`.
- Every row the seed writes has `seeded: true`. `sessions` has no `seeded` field: the reset finds them through the seeded users.
- The bank account is fake even on a live deployment, where it reads as ERROR ("No válida", `failureCode: "MODO_PRUEBA"`) so no request goes to the fake client by mistake. For a real stage payment, Carlos registers a real CLABE and the lease is moved to it with `leases.update` (or the seed is changed to use that account).
- The seed also writes one lender share link for Ana (`label: "Demo"`, `seeded: true`, 30 days from the seed), so `/r/<token>` has real data on dev. `npx convex run demo:links '{}'` prints Ana's tenant page and lender report tokens and URLs (`internal.demo.links`).
- In static SMS mode the app's "Iniciar sesión" lists this cast through `auth.demoAccounts` (section 6) and signs a tapped account in with the static code, so the demo needs no typing: "Arrendador · 5 rentas" for Carlos, "Inquilina · Depto 3" for Ana (with her real celular when `anaPhone` is set), then Luis, María, Jorge and Sofía.
- `seed` is idempotent: when the demo phones already belong to seeded users it returns `{ alreadySeeded: true }` and writes nothing. It refuses (throws) when a non-seeded account holds one of the demo phones. `reset` is the way to re-run it.
- `reset` deletes, in one transaction: every `seeded` row; the demo live charge; every charge of a seeded landlord, with its attempts, payments and declared payments (including ones made during the demo); the rows a seeded user created during the demo (units, tenants, leases, tenant links, bank accounts, share links, invites); the seeded users' sessions and SMS codes; and the seeded users. Tenant rows of other landlords linked to a seeded user are unlinked (`userId` cleared), not deleted. `webhook_events` are kept as a log. It then seeds again.

---

## 8. Backend functions per screen

Every function takes `sessionToken` unless it is marked "token". Queries are live subscriptions on iOS.

### iOS: shared
| Screen | Functions |
| --- | --- |
| Sign-in: Empezar (phone, code, name if new) and Iniciar sesión (phone, code; "Crear cuenta" when `isNewUser`) | `auth.requestCode`, `auth.verifyCode`, `auth.completeSignUp` (mutations) |
| Iniciar sesión picker "¿Con qué cuenta entras?" (static SMS only) | `auth.demoAccounts({})` (query, no session): `Array<{ name, phone, role: "arrendador" \| "inquilino" \| "sin_rentas", detail }>`, `[]` unless static SMS (section 6). A tap runs `auth.requestCode`, then `auth.verifyCode` with its `demoCode`; `isNewUser`, `needsName` or no `demoCode` hand over to the phone flow with that celular. The welcome screen subscribes while it shows. |
| Inicio (home) | `auth.me` (`isLandlord` decides whether Cobros shows; `pendingInvites` for "Te invitan a cobrar" and the tab badge; `sentInvitesPending` keeps the home instead of the choices), `charges.listForTenant()` ("Tu renta": active rentals, and ended ones while a month is still payable), `invites.listMine` ("Invitación enviada" rows for pending invites), and the Cobros functions below when `isLandlord` |
| Cuenta tab | `auth.me` (query: user, `isLandlord`, `isTenant`, pending invites for my phone, `sentInvitesTotal` for the "Invitaciones enviadas" row), `push.unregister` then `auth.logOut`; the CLABE section uses `bankAccounts.listMine` when `isLandlord` |
| App start | `auth.renewSession` (mutation, also on returning to the foreground), `auth.me` (`today`), or `appState.today` (query) |
| Avisos (after sign-in, and whenever iOS hands over a device token) | `push.register({ sessionToken, token, environment: "development" \| "production" })` (mutation, upsert; a malformed token throws `DATOS_INVALIDOS`), `push.unregister({ sessionToken, token })` (mutation, removes only the caller's own row) |

### iOS: collecting rent
| Screen | Functions |
| --- | --- |
| Cobros (in Inicio) | `charges.listForLandlord({ period })`: `{ today, period, rows, overdue }`. `rows` are the month's charges with unit, tenant name, amount, status badge, the latest attempt status and `leaseEnded: boolean` (the lease's status is `ended`); `overdue` has the same shape and lists the unpaid charges from earlier months that the tenant can still pay (`leaseAllowsPayment`: the lease is active, or ended with the charge due on or before its end date, the same rule as `payments.pagarPush`), oldest due date first (always present, empty when none). The app shows an ended lease's row as "Depto 3 · octubre · renta terminada"; the month's total and bar still count only `rows`. `hasHistory: boolean` is true once the landlord has a charge in a month before the current one, which shows the "Historial" row. No score. Also `leases.list` and `bankAccounts.listMine` for setup, upcoming rentals and the failed-CLABE alert. |
| Historial (from Cobros) | `charges.historyForLandlord()`: `{ today, period, months, years }`, each month with charges through the current one, newest first, by the month the charge was due. The top total is the current year's entry of `years`. |
| Historial month | `charges.listForLandlordMonth({ period })`: `{ today, period, rows }`, the month's rows in the `listForLandlord` shape, without `overdue`. Rows open the charge detail. |
| Rentas | `leases.list` (with tenant phone and account alias), `units.list` (free units), `charges.listForTenant()` (rentals you pay) |
| Rental detail | a rental you pay: `charges.listForTenant()`; one you collect: `leases.list` (the lease), `charges.listForLease({ leaseId })`: the lease's last 12 rent charges, newest first, for the twelve-month strip and payment list, then every extra (newest due first, then newest created) for "Otros cobros". Each item carries `kind` ("rent" or "extra"), and an extra its `category` and `label`. "Nuevo cobro" calls `charges.createExtra`. |
| Nueva renta | `units.list`, `tenants.list`, `bankAccounts.listMine`; on save `units.create` and `tenants.create` when new, then `leases.create` |
| "Cobrar ahora" sheet (full sheet) | `payments.cobrarAhora({ chargeId, kind })`: "Enviar a su celular" (`push`) or "Mostrar código QR" (`qr`, shown on the landlord's phone for the tenant to scan in person). Returns `{ attemptId }`; then `attempts.get({ attemptId })` (query) |
| Charge detail | `charges.getForLandlord` (with the active declaration), `declared.declare`, `declared.undo`, `receipts.get`; for an unpaid extra with no open request, `charges.deleteExtra` ("Eliminar cobro") |
| Properties / units | `units.list`, `units.create`, `units.update`, `units.archive` |
| Tenants and leases | `tenants.list`, `tenants.create`, `tenants.update` (name, celular), `leases.create` (also creates the tenant link and the current charge), `leases.update`, `leases.end`, `leases.getForLandlord` |
| Editar renta (rental detail, active lease) | `leases.update({ leaseId, rentCentavos?, dueDay?, bankAccountId? })` with only the changed fields; `bankAccounts.listMine` (the account question appears only when another usable CLABE exists) and `charges.listForLease` (the note on what happens to this month's charge, section 3). `CLABE_DE_PRUEBA` shows on the account step, or the rent step without one; `CUENTA_NO_VALIDA` on the account step. |
| Terminar renta (rental detail, active lease) | `leases.end({ leaseId, endDate })`. The app offers today or later (or the start date of a lease that hasn't begun) and confirms first: unpaid months due after the end date are removed, earlier ones stay payable, and ending today revokes the tenant link. |
| Tenant link | `tenantLinks.getForLease` (returns the URL), `tenantLinks.regenerate` ("Generar nuevo enlace") |
| CLABE | `bankAccounts.listMine`, `bankAccounts.register({ alias, holderName, clabe, entity })` (mutation that schedules the Pey action), `bankAccounts.setDefault` (not built yet: `bank_accounts` has no default field, so the lease form picks the account explicitly) |
| Invites received | `invites.listForMe`, `invites.accept({ inviteId, bankAccountId })`, `invites.decline` |
| Simular pago (when `auth.me.fakePey`) | `devtools.simulatePayment({ attemptId })` on a pending request |

### iOS: paying rent
| Screen | Functions |
| --- | --- |
| Tu renta (in Inicio) | `charges.listForTenant()`: every lease on a tenant row linked to me, active and ended, active first, then by unit: `Array<{ leaseId, unitLabel, landlordName, rentCentavos, dueDay, startDate, endDate?: string, status: "active" \| "ended", charges: Array<{ _id, period, dueDate, amountCentavos, status, paidVia?, paidDate?, badge, latestAttempt, payable: boolean }> }>` with the last 12 rent charges each, newest first, then every extra, newest due first (each item also has `kind`, and an extra `category` and `label`). `payable` is true for an unpaid charge of an active lease, or of an ended lease when due on or before its end date (what `payments.pagarPush` accepts). Ended leases are kept for their history and their payable charges (milestone 3 rule). No landlord phone or CLABE. Each charge carries `paidVia` and `badge` ("Pagado · sin CoDi®" when declared). |
| "Pagar" | `payments.pagarPush({ chargeId })` (push to my own celular; no QR in the app, because a QR on the payer's own screen cannot be scanned by their bank app), `attempts.get` (status, countdown) |
| Receipt | `receipts.get({ chargeId })`. The PDF is built on the device. |
| Puntaje (tab, everyone) | `score.mine()`: score, tier, components, months, `history` (the chart) and `nextStep` (returned but not shown in the app since 2026-11-21: the hero gives no instructions; `scoreIfLate` is not shown either); `reports.sample()` (the explainer and sample report for someone who pays no rent); `shareLinks.listMine` (the "Enlaces" row and its count of active links). "Lo que ve el banco" is built on the phone from `score.mine` and the account name (`auth.me`), with no call: nothing is shared until a link exists. |
| Compartir con un banco o una financiera | `shareLinks.consent()` (text to show), `shareLinks.create({ consent: true, label? })`, `shareLinks.listMine`, `shareLinks.revoke` |
| Invitar a mi arrendador | `invites.create({ landlordPhone, landlordName?, unitLabel, rentCentavos, dueDay, startDate })`, `invites.listMine`, `invites.revoke` |

### Payment API shapes (milestone 2, as built)
Types are TypeScript as returned over the wire. `?` fields are omitted when unset. Ids are strings; numbers are JSON numbers (decode as `Double`).

`LatestAttempt = { _id: Id<"payment_attempts">, kind: "push" | "qr", status: "created" | "pending" | "paid" | "expired" | "failed", expiresAt?: number } | null`: the newest attempt of the charge (any kind). It is on every charge row of `charges.listForLandlord` (`rows[]` and `overdue[]`, which also carry `leaseEnded: boolean`), `charges.listForLease` (each item) and `charges.listForTenant` (each `charges[]` item). `expiresAt` is set once Pey accepted the request.

| Function | Args | Returns |
| --- | --- | --- |
| `payments.cobrarAhora` (mutation) | `{ sessionToken, chargeId, kind: "push" \| "qr" }` | `{ attemptId }`. Caller must be the charge's landlord and the lease active. Push goes to the tenant row's phone. QR: an open QR attempt for the charge (`created`, or `pending` and unexpired) is returned instead of creating another; the QR is shown on the landlord's phone. `initiatedBy: "landlord"`. |
| `payments.pagarPush` (mutation) | `{ sessionToken, chargeId }` | `{ attemptId }`. Caller must be the user linked to the charge's tenant row. Push goes to the caller's own phone (`users.phone`). The lease must be active, or ended with the charge due on or before its end date. `initiatedBy: "tenant_app"`. |
| `attempts.get` (query) | `{ sessionToken, attemptId }` | `{ _id, kind: "push" \| "qr", status, qrString?: string, expiresAt?: number, failureCode?: string, amountCentavos: number, chargeId, chargeStatus: "scheduled" \| "sent" \| "paid" \| "late" \| "expired", chargeKind: "rent" \| "extra", chargeLabel?: string, chargePeriod: "YYYY-MM", paidAt?: number (ms; the attempt's, else the charge's), tenantName: string, unitLabel: string }`. For the charge's landlord or linked tenant only. No phones, CLABE or Pey error text. |
| `receipts.get` (query) | `{ sessionToken, chargeId }` | `{ folio: string ("RC-" + numRef), landlordName, tenantName, unitLabel, kind: "rent" \| "extra", concept: string \| null (null for rent, where the month says it; "Depósito en garantía" for a deposit, else the extra's label; the iOS receipt shows it as "Concepto" instead of "Mes"), period: "YYYY-MM", periodLabel: string ("noviembre 2026"), amountCentavos: number, paidAt?: number (ms; missing only on a declared payment without a time), paidDate: "YYYY-MM-DD", paidVia: "codi" \| "declared", dueDate: "YYYY-MM-DD", daysLate: number, trackingKey?: string (SPEI clave de rastreo, CoDi® only), codiFolio?: string (20-digit CoDi® folio = attempt `peyCodiId`, push only) }`. Paid charges only, for the landlord or linked tenant; otherwise `NO_ENCONTRADO`. No CLABE, no phones. |
| `auth.me` (query) | `{ sessionToken }` | as before, plus `fakePey: boolean` (true when `PEY_MODE` is not `live`) and `today: "YYYY-MM-DD"` (the stored server date, the same as `appState.today`: Mexico City, or the demo date after `demo.reset`), `sentInvitesTotal: number` (invites the caller sent, any status) and `sentInvitesPending: number` (those still pending and unexpired). The app shows "Simular pago" (`devtools.simulatePayment({ sessionToken, attemptId })`) on pending requests when `fakePey` is true, and uses `today` for every date it shows or sends (month strip, "empieza el", Próximas, Nueva renta's start date). |
| `auth.renewSession` (mutation) | `{ sessionToken }` | `{ expiresAt: number }` (ms). Renews the session to now + 180 days when the last renewal is more than a day old, else returns the current expiry without writing. `NO_AUTORIZADO` for a missing or expired session. |
| `bankAccounts.listMine` (query) | `{ sessionToken }` | `Array<{ _id, alias, holderName, entity: "PERSON" \| "BUSINESS", clabe, status: "REGISTERING" \| "REGISTER_FAILED" \| "PENDING" \| "PROCESSING" \| "ACTIVE" \| "ERROR", failureCode?: "CLABE_RECHAZADA" \| "SIN_RESPUESTA" \| "MODO_PRUEBA", activeLeaseCount: number, isPeyTestAccount, mode: "fake" \| "live", activatedAt?, lastCheckedAt?, createdAt }>`, newest first. `status` is the effective status (section 3). `failureCode` is present only for REGISTER_FAILED and ERROR: `CLABE_RECHAZADA` (Pey or CoDi® refused the CLABE: "CoDi® no aceptó esta CLABE."), `SIN_RESPUESTA` (registration got no answer or a server error; adding it again may work), `MODO_PRUEBA` (added while the deployment ran fake Pey; add it again). `activeLeaseCount` counts the caller's active leases paying into the account: the CLABE alert should consider only accounts with `activeLeaseCount > 0`. Never `errorMessage`. |
| `bankAccounts.register` (mutation) | `{ sessionToken, alias, holderName, clabe, entity }` | the new account id. `DATOS_INVALIDOS`, `CLABE_INVALIDA`, `CLABE_REPETIDA`. |
| `leases.create`, `leases.update` (mutations) | unchanged | also `CLABE_DE_PRUEBA` (section 6). `leases.create` checks the start date against the stored date (`auth.me.today`), never the clock. |

Errors thrown by the two mutations: `NO_AUTORIZADO`, `NO_ENCONTRADO`, `RENTA_TERMINADA`, `YA_PAGADO`, `CUENTA_NO_VALIDA`, `SOLICITUD_PENDIENTE` (push only), `CELULAR_NO_PERMITIDO` (live push only), `MONTO_NO_PERMITIDO` (live only).

`failureCode` values on a failed attempt that the UI should explain:

| failureCode | Meaning | Suggested copy |
| --- | --- | --- |
| `SERVICE_UNAVAILABLE` | Pey answered 503 | "CoDi® no está disponible. Intenta de nuevo en unos minutos." |
| `NETWORK_ERROR` | no answer from Pey | same as above |
| `GUARD_ACCOUNT_NOT_ACTIVE` | the CLABE is not ACTIVE (often found by the recheck right before the request) | "CoDi® no aceptó esta CLABE." |
| `GUARD_ACCOUNT_NOT_OWNED` | the account is not the landlord's | "CoDi® no aceptó esta CLABE." |
| `GUARD_PHONE_NOT_ALLOWED` | live push to a phone off the allow-list (08:07 job or a race) | "Este celular todavía no puede recibir cobros." |
| `GUARD_OVER_CAP`, `GUARD_ONE_CENTAVO_ONLY`, `GUARD_TEST_CLABE_AMOUNT`, `GUARD_AMOUNT_INVALID` | live amount rules | "Este monto no se puede cobrar todavía." |
| `GUARD_CHARGE_PAID` | paid while the request was being sent | "Esta renta ya está pagada." |
| `GUARD_PENDING_EXISTS` | another request of the same kind was already open | "Ya hay una solicitud pendiente." |
| `PEY_NOT_CONFIGURED` | live account, no live key on this deployment | generic "No se pudo enviar. Intenta de nuevo." |
| anything else | a Pey `error.type` | generic "No se pudo enviar. Intenta de nuevo." |

### Web
| Page | Functions |
| --- | --- |
| `/t/[token]` | `tenantPage.get({ token })` (query, token): tenant first name, unit label, current charge, history. No score, no landlord phone. Also `tenantPage.pagarPush({ token, chargeId })` and `tenantPage.pagarQr({ token, chargeId })` (milestone 3; the web page is where the tenant gets a QR, since it can be opened on another screen). |
| `/r/[token]` | `reports.byToken({ token })` (query, token), `reports.recordView({ token })` (mutation, token) |
| `/r/ejemplo` | `reports.sample()` (query, no credentials) |
| `/i/[token]` | `invites.getPublic({ token })` (query, token): inviter's first name, unit label, status |
| `/` | `reports.sample()` for the embedded preview card |

### Milestone 3 API shapes (as built)
Same conventions as the milestone 2 shapes above: TypeScript as returned over the wire, `?` fields are omitted when unset, ids are strings, numbers are JSON numbers (decode as `Double`), money is integer centavos, instants are milliseconds since the epoch, dates are `"YYYY-MM-DD"` (Mexico City) and periods `"YYYY-MM"`. Every function that takes `sessionToken` can also throw `NO_AUTORIZADO`. URLs are built on `PUBLIC_WEB_URL` (default `https://rentacuenta.com`, no trailing slash): `/t/<token>`, `/r/<token>`, `/i/<token>`. URL tokens are 22-character base64url strings.

Shared types:

- `Tier = "Excelente" | "Bueno" | "En construcción"`
- `ScoreComponent = { key: "onTime" | "history" | "streak" | "avgLate", label: string, points: number, maxPoints: number, explanation: string }`. In this order: "Pagos a tiempo" (max 40), "Historial" (30), "Racha actual" (20), "Días de atraso" (10). `points` is rounded half up to 1 decimal; the total score is rounded once from the exact fractions, so it can differ by 0.1 from the sum of the rounded points. `explanation` is one impersonal Spanish sentence, usable in the app and on the report, for example "11 de 12 meses pagados a tiempo, a más tardar 3 días después de la fecha de pago."
- `ScoreMonth = { period, periodLabel: string ("noviembre 2026"), dueDate, paidDate?: string (missing when unpaid), paid: boolean, onTime: boolean, daysLate: number (0-15; an unpaid counted month is 15), amountCentavos: number }`. Counted months only, newest due date first. Declared months never appear.
- `Report = { status: "ok", tenantName: string (the tenant's account name, in full), score: number | null, tier: Tier, monthsCounted: number, onTimeMonths: number, streakMonths: number, totalDaysLate: number, components: ScoreComponent[], months: ScoreMonth[], verifiedNote: "Verificado con CoDi®", generatedAt: number (ms), generatedDate: "YYYY-MM-DD" }`. Nothing else: no phones, landlord, CLABE or bank, unit label or address, declared data, seeded flags, ids or tracking keys.
- `Unavailable = { status: "unavailable" }`.
- `ScoreHistoryPoint = { period, periodLabel: string ("octubre 2026"), score: number, tier: Tier }`: the score as it stood after each period with a counted month, oldest first, from `scoreHistory` in `convex/lib/score.ts` (`computeScore` over the counted charges of that period and every earlier one, with today's date). Two rentals in one month make one point. The last point always equals `score`; empty while N = 0. Only in `score.mine`.
- `ScoreNextStep = { period, periodLabel, dueDate, graceEndDate, amountCentavos: number, scoreIfOnTime: number, tierIfOnTime: Tier, scoreIfLate: number, tierIfLate: Tier }`: the next month to pay, across every rental, chosen by `nextChargeFor` in `convex/lib/tenantScore.ts`: the soonest-due charge that does not count yet (unpaid, `today ≤ graceEndDate`, and payable: `leaseAllowsPayment`), or, for an active lease with none, its next month after the newest charge (not created yet; skipped when due after the lease's end date). `scoreOutlook` in `convex/lib/score.ts` re-runs `computeScore` with that month paid through CoDi® on the later of today and its due date (`scoreIfOnTime`) and 15 days after its due date, which counts the same as never paying it (`scoreIfLate`). `null` when no month is coming (no rentals, or only ended ones with nothing payable). Present also while N = 0, so the app can say when the first month is due. Only in `score.mine`; the lender report never has `history` or `nextStep`.

**Tenant (iOS)**

| Function | Args | Returns, errors, who |
| --- | --- | --- |
| `score.mine` (query) | `{ sessionToken }` | `{ today: "YYYY-MM-DD", hasRentals: boolean, score: number \| null, tier: Tier, monthsCounted: number (N), onTimeMonths: number (O), streakMonths: number (S), totalDaysLate: number (L), components: ScoreComponent[], months: ScoreMonth[] }`. Any signed-in user. The input is every charge of every `tenants` row linked to the user (all landlords, active and ended leases). `score` is null and `components` is empty while N = 0; `hasRentals` is false when no tenant row is linked at all. Also (2026-11-21) `history: ScoreHistoryPoint[]` and `nextStep: ScoreNextStep \| null`, below. |
| `shareLinks.consent` (query) | `{}` | `{ version: string, text: string }`: the consent text to show before `create`. The version is stored on the link. |
| `shareLinks.create` (mutation) | `{ sessionToken, consent: boolean, label?: string }` | `{ shareLinkId, token, url, expiresAt: number (ms, created + 30 days) }`. `CONSENTIMIENTO_REQUERIDO` unless `consent` is true; `SIN_HISTORIAL` while `score.mine` would give a null score; `DATOS_INVALIDOS` for a label over 60 characters (it is trimmed; empty means none). |
| `shareLinks.listMine` (query) | `{ sessionToken }` | `Array<{ _id, label?: string, token, url, status: "active" \| "expired" \| "revoked", createdAt: number, expiresAt: number, revokedAt?: number, viewCount: number, lastViewedAt?: number }>`, newest first. Expiry is computed when read. |
| `shareLinks.revoke` (mutation) | `{ sessionToken, shareLinkId }` | `null`. Only the link's tenant (`NO_ENCONTRADO` otherwise). Revoking twice is a no-op. |
| `invites.create` (mutation) | `{ sessionToken, landlordPhone: string (any written form, normalized), landlordName?: string, unitLabel: string, rentCentavos: number, dueDay: number (1-31), startDate: "YYYY-MM-DD" }` | `{ inviteId, token, url, expiresAt: number (ms, created + 14 days) }`. `TELEFONO_INVALIDO`; `TELEFONO_PROPIO` (own celular); `DATOS_INVALIDOS` for an empty or long (>80) unit label, a name over 120, rent not a positive integer, a bad due day, or a start date before `leaseStartDateFor(today, dueDay)` (today, or the 1st of next month when this month's pay day has passed) or more than 366 days ahead. |
| `invites.listMine` (query) | `{ sessionToken }` | `Array<{ _id, landlordPhone, landlordName?: string, unitLabel, rentCentavos, dueDay, startDate, status: "pending" \| "accepted" \| "declined" \| "revoked" \| "expired", token, url, createdAt, expiresAt, respondedAt?: number }>`, newest first. `expired` is computed when read. |
| `invites.revoke` (mutation) | `{ sessionToken, inviteId }` | `null`. The inviting tenant only (`NO_ENCONTRADO`). `INVITACION_NO_DISPONIBLE` when it is no longer pending; revoking twice is a no-op. |

**Landlord (iOS)**

| Function | Args | Returns, errors, who |
| --- | --- | --- |
| `charges.getForLandlord` (query) | `{ sessionToken, chargeId }` | The `charges.listForLandlord` row (`_id, leaseId, unitLabel, tenantName, period, dueDate, amountCentavos, status, paidVia?, paidDate?, badge, latestAttempt`) plus `leaseActive: boolean, graceEndDate, daysLate?: number, declared: { paidDate, method: "efectivo" \| "transferencia" \| "otro", note?: string, declaredAt: number } \| null` (the active declaration, only while the charge is paid with `paidVia: "declared"`). The charge's landlord only (`NO_ENCONTRADO`). No score. |
| `charges.historyForLandlord` (query) | `{ sessionToken }` | `{ today, period: "YYYY-MM" (the current month), months: Array<{ period, collectedCentavos, dueCentavos, chargeCount, paidCount, lateCount }>, years: Array<{ year: "YYYY", collectedCentavos, dueCentavos }> }`. Every charge (rent and extras) whose `landlordId` is the caller and whose period is on or before the current month, read with `by_landlord_period`; months newest first, years newest first. `collectedCentavos` counts `status: "paid"` (CoDi® or declared), `dueCentavos` every charge of the month, `lateCount` `status: "late"`. Includes ended leases and deleted tenants; leases the caller pays are another landlord's charges and never appear. No score. |
| `charges.listForLandlordMonth` (query) | `{ sessionToken, period: "YYYY-MM" }` | `{ today, period, rows }`: the caller's charges of that period in the `charges.listForLandlord` row shape (with `leaseEnded`, tenant name `""` when the tenant is gone), earliest due first, then by unit. No `overdue`. `DATOS_INVALIDOS` for a malformed period. |
| `charges.createExtra` (mutation) | `{ sessionToken, leaseId, category: "deposit" \| "maintenance" \| "water" \| "electricity" \| "gas" \| "other", label?: string, amountCentavos: number, dueDate: "YYYY-MM-DD" }` | the new charge id. The lease's landlord only (`NO_ENCONTRADO`); `RENTA_TERMINADA` when the lease is not active; `DATOS_INVALIDOS` for a missing or too long label on "other" (1-24 characters after collapsing spaces; other categories ignore `label`), an amount that is not a positive whole number of centavos or is over $1,000,000, a date that is invalid, more than 366 days from today or after the lease's end date. Status `late` when the grace already ended and the account can receive payments (the midnight job's rule), else `scheduled`. Its own numRef. |
| `charges.deleteExtra` (mutation) | `{ sessionToken, chargeId }` | `null`. The charge's landlord only (`NO_ENCONTRADO`). `DATOS_INVALIDOS` for a rent charge, `YA_PAGADO` when paid or when any payment reached it, `SOLICITUD_PENDIENTE` while a push or QR is open. Deletes the charge with its closed attempts and undone declarations. |
| `declared.declare` (mutation) | `{ sessionToken, chargeId, paidDate: "YYYY-MM-DD", method: "efectivo" \| "transferencia" \| "otro", note?: string }` | `{ declaredPaymentId }`. Sets the charge `paid` with `paidVia: "declared"`, `paidDate` and `daysLate`; badge "Pagado · sin CoDi®". The charge's landlord only (`NO_ENCONTRADO`). `DATOS_INVALIDOS` (invalid date, a date after today, note over 200 characters), `YA_PAGADO` (already paid, by CoDi® or declared), `SOLICITUD_PENDIENTE` (a push or QR is open: created, or pending and unexpired). Allowed on ended leases. |
| `declared.undo` (mutation) | `{ sessionToken, chargeId }` | `{ status: "scheduled" \| "expired" \| "late" }`, the restored status (rules in section 3). Clears `paidVia`, `paidDate`, `daysLate`; the declaration row gets `undoneAt`. `NO_ENCONTRADO`, `NO_DECLARADO`. |
| `tenantLinks.getForLease` (query) | `{ sessionToken, leaseId }` | `{ token, url, createdAt: number } \| null` (null when the lease has no open link, for example after it ended). The lease's landlord only (`NO_ENCONTRADO`). |
| `tenantLinks.regenerate` (mutation) | `{ sessionToken, leaseId }` | `{ token, url, createdAt }`. Revokes the open link and creates a new one in the same mutation; also works on an ended lease. `NO_ENCONTRADO`. |
| `tenants.update` (mutation) | `{ sessionToken, tenantId, name?: string, phone?: string }` | `null`. The tenant row's landlord only (`NO_ENCONTRADO`). Name trimmed, 1-120 characters (`DATOS_INVALIDOS`). Phone normalized like `tenants.create`: `TELEFONO_INVALIDO`, `TELEFONO_PROPIO`, `INQUILINO_EXISTE` (another of my tenants has it). A changed phone re-links the row (`userId`) to the account with that phone, or to none, so the old number's owner stops seeing the rental and its months in their score. |
| `invites.listForMe` (query) | `{ sessionToken }` | `Array<{ _id, fromName: string, fromPhone: string, unitLabel, rentCentavos, dueDay, startDate, createdAt, expiresAt }>`: pending, unexpired invites to the caller's phone, newest first. `auth.me.pendingInvites` keeps returning the same invites (without `fromPhone`); its length is the badge count. |
| `invites.accept` (mutation) | `{ sessionToken, inviteId, bankAccountId }` | `{ leaseId, unitId, tenantId }`. Caller's phone must equal `landlordPhone` (`NO_ENCONTRADO` otherwise). `INVITACION_NO_DISPONIBLE` (not pending or expired), `CUENTA_NO_VALIDA` / `NO_ENCONTRADO` (the account is `REGISTER_FAILED`, `ERROR` or not the caller's), `TELEFONO_PROPIO`, `DATOS_INVALIDOS`. In one mutation: a new unit labeled `unitLabel`; the caller's tenant row with the inviter's phone (reused if it exists, else created with the inviter's name), linked to the inviter; an active lease with `createdFrom: "invite"` and start date = the later of the invite's `startDate` and `leaseStartDateFor(today, dueDay)`; its tenant link; this month's charge when the lease covers it. |
| `invites.decline` (mutation) | `{ sessionToken, inviteId }` | `null`. Same caller rule as `accept`; `INVITACION_NO_DISPONIBLE` when not pending. |

**Web (token only, no session)**

| Function | Args | Returns, errors |
| --- | --- | --- |
| `reports.byToken` (query) | `{ token }` | `Report \| Unavailable`. Unknown, revoked and expired tokens all give exactly `{ status: "unavailable" }`. Server-rendered on `/r/[token]`; the link preview uses `tier`, `score` and `monthsCounted` only. |
| `reports.recordView` (mutation) | `{ token }` | always `null`. Increments `viewCount` and sets `lastViewedAt` only for an active link. |
| `reports.sample` (query) | `{}` | `Report` (always `status: "ok"`): "Ana López", 13 months paid through CoDi® (the oldest 4 days late, the rest on the due date, the 1st of each month), ending this month: 83.0 Excelente, N 13, O 12, S 12, L 4. Reads nothing from the database. For `/r/ejemplo`, the landing card and the iOS Puntaje explainer ("Ejemplo" and its report preview). |
| `tenantPage.get` (query) | `{ token }` | `Unavailable` for an unknown or revoked token; otherwise `{ status: "ok", tenantFirstName: string, unitLabel: string, landlordFirstName: string, leaseStatus: "active" \| "ended", rentCentavos: number, dueDay: number, currentCharge: TenantPageCharge \| null, unpaidCount: number, extras: TenantPageExtra[], history: TenantPageHistoryItem[] }`. `currentCharge` is the oldest unpaid rent charge the tenant can still pay, or the newest rent charge when none is unpaid (null only when the lease has no charge yet). `unpaidCount` counts the payable unpaid rent charges. `extras` are the unpaid extras the tenant can pay, oldest due first: `{ _id, label, period, amountCentavos, dueDate, status, badge, latestAttempt }`; the page lists them under "Otros cobros", each with its own "Pagar", and both pay functions accept them. No score, phones, CLABE or full landlord name. |
| | | `TenantPageCharge = { _id, period, periodLabel, amountCentavos, dueDate, status: "scheduled" \| "sent" \| "paid" \| "late" \| "expired", paidVia?: "codi" \| "declared", paidDate?: string, badge: "Pagado" \| "Pagado · sin CoDi®" \| "Pendiente" \| "Atrasado", payable: boolean, latestAttempt: { _id, kind: "push" \| "qr", status, expiresAt?: number, qrString?: string } \| null }`. `expiresAt` and `qrString` (QR only) are present only while that attempt is open. |
| | | `TenantPageHistoryItem = { _id, kind: "rent" \| "extra", label?: string, period, periodLabel, dueDate, amountCentavos, status, paidVia?, paidDate?, badge }`: the lease's last 12 rent charges plus its paid extras, newest due date first. |
| `tenantPage.pagarPush` (mutation) | `{ token, chargeId }` | `{ attemptId }`. A push to the tenant row's phone, `initiatedBy: "tenant_web"`. |
| `tenantPage.pagarQr` (mutation) | `{ token, chargeId }` | `{ attemptId }`. A QR to show on the web page and scan with the bank app on the phone; an open QR attempt of the charge is returned instead of creating another. `initiatedBy: "tenant_web"`. |
| | | Errors of both: `NO_ENCONTRADO` (unknown or revoked token, or a charge of another lease), `RENTA_TERMINADA` (the lease ended before the charge's due date), `YA_PAGADO`, `CUENTA_NO_VALIDA`, `SOLICITUD_PENDIENTE` (push only), `CELULAR_NO_PERMITIDO` (live push only), `MONTO_NO_PERMITIDO` (live only). |
| `tenantPage.attempt` (query) | `{ token, attemptId }` | `{ _id, kind: "push" \| "qr", status, qrString?: string, expiresAt?: number, failureCode?: string, amountCentavos, chargeId, chargeStatus, paidAt?: number } \| null`: `attempts.get` without the names. Null for an unknown or revoked token or an attempt of another lease. |
| `invites.getPublic` (query) | `{ token }` | `{ status: "pending" \| "accepted" \| "declined", fromFirstName: string, unitLabel: string, expiresAt: number } \| Unavailable`. Unknown, revoked and expired invites are `{ status: "unavailable" }`. |

Consent text (version `2026-11-21`, from `shareLinks.consent`): "Autorizo que quien tenga este enlace vea mi nombre, mi puntaje de renta y mis pagos verificados con CoDi® durante 30 días. No se comparten mi celular, mi dirección ni los datos de mi arrendador. Puedo desactivar el enlace cuando quiera."
### Internal only
- Pey: `pey.actions.sendPush`, `pey.actions.createQr`, `pey.actions.registerBankAccount`, `pey.attempts.loadForSend`, `pey.attempts.markPending`, `pey.attempts.markFailed`, `pey.webhook.process`, `devtools.autopay` (fake mode, `FAKE_PEY_AUTOPAY_SECONDS`).
- Jobs: `jobs.midnight`, `jobs.morningPushes`, `jobs.dueTomorrowReminders`, `jobs.expireAttempt`.
- Avisos: `push.deliver`, `push.loadDelivery`, `push.recordDelivery`, `apns.send`; dev tools `push.sendTest({ userId? | phone?, title?, body? })` (dev deployment only: `npx convex run push:sendTest '{"phone":"5512345678"}'`) and `push.recent({ userId?, limit? })` (the newest notifications with their status, and the person's devices by environment and last six token characters).
- Bank accounts: `bankAccounts.pollPending`, `bankAccounts.applyStatus`.
- Admin and demo: `allowList.add`, `allowList.remove`, `auth.adminResetPin`, `demo.links()` (Ana's `/t` and `/r` tokens and URLs: `npx convex run demo:links '{}'`), `demo.seed({ demoDate, anaPhone? })`, `demo.reset({ demoDate, anaPhone? })` (deletes the `seeded` rows, the demo live charge and everything hanging off them or created by the seeded users, then seeds again; see "Demo data as built" in section 7), `appState.setToday` (tests and demo only).

---

## 9. iOS app structure

```
ios/
  project.yml                 XcodeGen spec (app target, test scheme, Debug/Release configs)
  Config/Debug.xcconfig       CONVEX_URL = dev deployment URL
  Config/Release.xcconfig     CONVEX_URL = prod deployment URL
  Rentacuenta/                App target: SwiftUI views, ConvexMobile adapter, Keychain, PDF, QR image
  Packages/RentacuentaCore/   Swift package: models, view models, formatting, score display, validation
    Sources/RentacuentaCore/
    Tests/RentacuentaCoreTests/
```

- **XcodeGen**: `project.yml` declares the app target, iOS 26 deployment target (raised from 18 on 2026-11-19 so the Liquid Glass APIs need no availability checks; the demo phones run iOS 27), the local package `Packages/RentacuentaCore`, the remote package `https://github.com/convex/convex-swift` (product `ConvexMobile`), `INFOPLIST_KEY_CONVEX_URL = $(CONVEX_URL)`, and the brand color asset `#3D35B5`. The `.xcodeproj` is generated and git-ignored.
- **RentacuentaCore** does not depend on ConvexMobile or UIKit, so `swift test` runs on macOS quickly. It defines:
  - a `Backend` protocol (`subscribe<T: Decodable>(_ name: String, args: [String: Any]) -> AsyncThrowingStream<T, Error>`, `mutation`, `action`);
  - DTOs, and view models (`@Observable`) for phone sign-in, Cobros, CobrarAhora, MiRenta, Pagar, Score, Share and Invite;
  - `Money` (centavos ↔ "$12,500.00" with the es-MX locale);
  - the status-to-badge mapping;
  - phone, SMS code and CLABE validators (including the CLABE check digit);
  - wrong-code messaging;
  - the QR countdown;
  - `ReceiptModel` (lines of text, including the CFDI disclaimer).
  Tests use a `FakeBackend`.
- **Convex client**: the app target has `ConvexBackend: Backend`, which wraps one shared `ConvexClient(deploymentUrl:)`. Subscriptions use `convex.subscribe(to:with:yielding:)` consumed as `.values` inside `.task`, so they cancel automatically when the view goes away (https://docs.convex.dev/client/swift). Live green rows come from the `charges.listForTenant/Landlord` subscriptions. The "Cobrar ahora" sheet uses `.presentationDetents([.medium])` so the row stays visible behind it.
- **Numbers over the wire**: every numeric argument is sent as a Swift `Double`. A Swift `Int` would be encoded as Convex int64, which `v.number()` validators reject. Numeric results are decoded as `Double` and converted to integer centavos in Core with `Int((x).rounded())`. If plain `Double` decoding of ConvexMobile values fails, use the `@ConvexFloat` pattern described at https://docs.convex.dev/client/swift/data-types in the adapter layer only.
- **Session**: the raw `sessionToken` is stored in the Keychain (`kSecClassGenericPassword`, service `com.rentacuenta.session`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). On `NO_AUTORIZADO` the app deletes it and shows login.
- **QR**: `CIFilter.qrCodeGenerator()` with message = `qrString` and correction level M, scaled with nearest-neighbor. It shows a 10:00 countdown from `expiresAt`, and the "Pagado" state when the charge flips. The same code runs in Core tests because CoreImage is available on macOS.
- **PDF receipts**: `UIGraphicsPDFRenderer`, A4/Letter, drawn from `ReceiptModel`, shared with `ShareLink`. The receipt has the folio ("RC-" + the charge's numRef, from `receipts.get`), period (for an extra, "Recibo de pago" with its `concept` instead of the month), amount, paid date and time, "Pagado con CoDi®", the CoDi® tracking key if present, and the disclaimer. There are no receipts for declared payments, only a "declarado" label.
- **UI rules from the decisions**: a native tab bar with the same four tabs for everyone (Inicio, Rentas, Puntaje, Cuenta; Puntaje added 2026-11-21), Apple's standard components (`List`, `Form`, toolbars, sheets, system button styles) with the system's Liquid Glass, Dynamic Type, minimum 44-pt tap targets, status that is always a word (colored text, no badges), "tú" and "arrendador" in the copy.
- **As built (milestone 1)**:
  - The package lives at `ios/RentacuentaCore` (not `ios/Packages/RentacuentaCore`). The Convex client is `https://github.com/get-convex/convex-swift` 0.8.2 or later, product `ConvexMobile`.
  - Core splits the backend into two protocols. `ConvexTransport` (mutation and subscribe by function name, with `WireValue` arguments that only allow string, Double and Bool) is implemented in the app by `ConvexMobileTransport`. `RentacuentaAPI` has one typed method per backend function. `ConvexAPI` implements it on top of the transport, and `FakeAPI` implements it in memory for previews, unit tests and UI tests.
  - `CONVEX_URL` comes from `ios/Config/Local.xcconfig` (git-ignored, copied from `Local.example.xcconfig`). Release also reads `ios/Config/Release.local.xcconfig` for the prod URL. With no URL, the app runs in demo mode on `FakeAPI`. The launch argument `-useFakeBackend` (plus `-fakeSeed empty|landlord|landlordWithLease|tenant|both`) forces the fake backend, which the XCUITests use.
  - TestFlight: `ios/scripts/testflight.sh` (archive, export, upload; pass `--skip-upload` to stop after the export). Team ID `497964PB6L`.

---

## 10. Web structure (`/web`)

Next.js 16 (App Router; pin the latest 16.x patch, given the November 2026 security release, https://nextjs.org/blog), TypeScript, and plain CSS (`app/globals.css` plus CSS Modules where useful). There is no UI framework.

```
web/app/
  layout.tsx            lang="es-MX", metadataBase, fonts = system stack
  page.tsx              landing for judges: pitch line, how it works, link to /r/ejemplo, privacy link
  t/[token]/page.tsx    tenant page (reactive, see below)
  r/[token]/page.tsx    lender report (server-rendered, not reactive)
  r/[token]/opengraph-image.tsx
  r/ejemplo/page.tsx    static segment, takes precedence over [token]
  r/ejemplo/opengraph-image.tsx
  i/[token]/page.tsx    invite landing: "Ana te invitó…" + "Abrir en la app" (rentacuenta:// URL) + TestFlight instructions
  privacidad/page.tsx   LFPDPPP privacy notice (draft, marked as needing legal review)
web/lib/convex.ts       NEXT_PUBLIC_CONVEX_URL, imports ../../convex/_generated/api
```

- **Server rendering**:
  - `/r/[token]`, `/r/ejemplo` and `/i/[token]` use `fetchQuery` in Server Components. The data is not reactive, and no Convex JavaScript runs in the browser.
  - `/t/[token]` uses `preloadQuery` on the server and `usePreloadedQuery` in a small client component, so the charge turns "Pagado" live while the tenant pays (https://docs.convex.dev/client/nextjs/app-router/server-rendering).
  - The pay buttons call Server Actions that use `fetchMutation(tenantPage.pagarPush | pagarQr)`.
  - Convex's Next.js server rendering support is marked beta.
- **Route params**: in Next.js 15 and later, `params` is a Promise (`const { token } = await params`).
- **Privacy headers**: token pages set `robots: { index: false, follow: false }` and `Referrer-Policy: no-referrer` (through `next.config` headers), and their responses are not cached (`dynamic = "force-dynamic"`).
- **Link previews**: `generateMetadata` on `/r/[token]` sets the title "Historial de renta verificado con CoDi®" and a description with the tier, score and number of months. There is no name, phone or landlord in the preview. `opengraph-image.tsx` renders a 1200×630 card with `next/og` `ImageResponse` in the brand color. Expired, revoked or unknown tokens get a generic preview, so a preview never reveals that a link once existed.
- **Copy**: the lender report uses "usted" and formal Spanish. All other pages use "tú".
- **Dev**: `next dev -p 3100`. Never use 5000, 7000 or 5432.

---

## 11. Deployment and environments

| | Dev | Prod |
| --- | --- | --- |
| Convex | dev deployment (`npx convex dev`, cloud) | prod deployment (`npx convex deploy`) |
| Convex env | `APP_ENV=dev`, `PEY_MODE=fake` (default), `PEY_WEBHOOK_SECRET` (a generated `whsec_…` in fake mode, or the dev key's secret when live), `PIN_PEPPER`, `SMS_MODE=static` (default), `PEY_ONE_CENTAVO_ONLY=true`, `PEY_PUSH_EXPIRATION_SECONDS=600` | `APP_ENV=prod`, `PEY_MODE=live`, `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER` (a different value), `SMS_MODE` (`static` for the demo, `live` once an SMS provider is wired up), `PEY_ONE_CENTAVO_ONLY=true`, `PEY_PUSH_EXPIRATION_SECONDS=600` |
| Pey webhook URL | `https://<dev>.convex.site/pey/webhook` (only with a second key) | `https://<prod>.convex.site/pey/webhook` |
| Web | `localhost:3100` with `.env.local` → dev URL | Vercel production, `NEXT_PUBLIC_CONVEX_URL` → prod URL |
| iOS | Debug config → dev URL, run in the simulator | Release config → prod URL, TestFlight |

Declare the variables in `convex/convex.config.ts` (`env: { … }`) so a missing or misspelled variable fails at deploy time. Use `v.optional` for the dev-only ones (https://docs.convex.dev/production/environment-variables). Required on both deployments: `APP_ENV` (`dev` | `prod`), `PIN_PEPPER`, `PEY_WEBHOOK_SECRET`. Optional: `PEY_MODE`, `PEY_API_KEY`, `PEY_ONE_CENTAVO_ONLY`, `PEY_PUSH_EXPIRATION_SECONDS`, `FAKE_PEY_AUTOPAY_SECONDS`, `SMS_MODE` (`static` | `live`, default `static`), `SMS_STATIC_CODE` (default `123456`), and `PUBLIC_WEB_URL` (base of the tenant, lender report and invite URLs, default `https://rentacuenta.com`). Code reads them through `convex/lib/env.ts`.

Avisos (APNs), all optional: `APNS_KEY_ID` (the key's id), `APNS_TEAM_ID` (`497964PB6L`), `APNS_PRIVATE_KEY` (the `.p8` contents; literal `\n` sequences are turned into newlines), `APNS_BUNDLE_ID` (`com.rentacuenta.app`) and `APNS_ENV` (`development` | `production`, default `development`). Until the first four are set, notifications run in fake mode: rows are recorded as `fake` and nothing is sent. Dev uses `APNS_ENV=development` for Debug builds installed from this Mac; prod uses `production` for TestFlight and App Store builds. The same key works for both environments. Set the key with `npx convex env set APNS_PRIVATE_KEY -- "$(cat AuthKey_XXXX.p8)"` and never print it back.

**Two keys vs one key**: Pey allows one webhook per key.

- **Two keys (preferred)**: each deployment has its own `PEY_API_KEY`, `PEY_WEBHOOK_SECRET` and webhook URL. Dev can switch to `PEY_MODE=live` for agent tests at 0.01.
- **One key (fallback)**: the key and its webhook belong to prod. Dev stays in `fake` mode permanently. All real 0.01 tests (agents and checkpoints) run against prod with the allow-list. Every Pey request carries `metadata.env`, so a stray event is recorded as `other_env` instead of being matched.

Other deployment notes:

- **Vercel**:
  - Connected to GitHub (`robertonevarez/rentacuenta`, connected 2026-11-20): every push to `main` deploys production, and other branches get preview deploys. The project is on the Hobby plan, which blocks a deploy unless the commit author's email belongs to the Vercel account owner (`robertonevarez@bittendevelopment.com`, linked to GitHub `robertonevarez`).
  - Project root directory `web`. Keep "include files outside the root directory" enabled so `../convex/_generated` resolves. `convex/_generated` is committed.
  - Pin Node 24 with `"engines": { "node": "24.x" }`. Vercel's default for new projects is now 26.x (https://vercel.com/docs/functions/runtimes/node-js/node-js-versions).
  - Convex prod is deployed from the repo root with `npx convex deploy` before or with the web deploy. Vercel does not deploy Convex.
- **Phones**: direct install from this Mac first with `ios/scripts/install-device.sh [name|UDID|all] [Debug|Release]`. It does development signing with automatic provisioning and the ASC API key, so new devices are registered on first build, then runs `xcrun devicectl device install app` and launches the app. Debug uses the dev Convex URL. Xcode Cloud builds `main` and delivers to TestFlight later, using `ios/ci_scripts/ci_post_clone.sh` to install XcodeGen and generate the project.
- **TestFlight (manual fallback)**: `xcodegen generate`, then `xcodebuild archive` (Release), then `xcodebuild -exportArchive` and upload with the App Store Connect API key (`-authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID`). The key is still missing on this Mac. Only one simulator or build runs at a time.
- **Secrets**: these exist only in Convex environment variables and git-ignored `.env.local` files: `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER`, `APNS_PRIVATE_KEY`, and the ASC key path. `.gitignore` covers `.env*`, `*.p8`, `ios/*.xcodeproj` and `build/`. The iOS and web builds contain only public Convex URLs.
- **Node**: Node 24 LTS locally (`.nvmrc` = `24`). The root `package.json` holds Convex and vitest. `web/package.json` holds Next.js.
- **Repo layout**: `/convex` (functions plus tests) with the root `package.json`, `/web`, and `/ios`.

---

## 12. Testing

### Layer 1: automatic (run before every commit or milestone)
| Area | File(s) | What it proves |
| --- | --- | --- |
| Score | `convex/lib/score.test.ts` | each definition (grace boundary at day 3 vs day 4, cap at 15, unpaid-after-grace, declared excluded, duplicates ignored, N < 3 tier). Demo fixture = 79.8 Bueno, then 83.0 Excelente. Paid one day late in the demo gives 82.9. `scoreHistory`: every point equals `computeScore` over the months up to it, the last equals the current score, nothing counted gives `[]`, two rentals in a month make one point. `scoreOutlook`: Ana's month due today gives 83.0 on time and 59.1 late, equal to running `computeScore` with that month paid; inside grace it uses today's days late (82.9). |
| Next step | `convex/lib/tenantScore.test.ts` | `nextChargeFor`: an unpaid month inside grace (until its last grace day), the lease's next month once this one is paid or past grace, a lease that starts later, ended leases (only a payable month, never one after the end), the soonest due across several rentals, `null` with nothing coming |
| Puntaje API | `convex/scoreMine.test.ts` | Ana on the demo day through `score.mine`: history ends at 79.8 and `nextStep` is November at 83.0 / 59.1 (and equals `computeScore` with the month paid today); after the live payment the history ends at 83.0 and the next step is December; a landlord gets `history: []`, `nextStep: null`; exact keys with no landlord, unit, phone or ids; `reports.byToken` has no `history` or `nextStep` |
| Auth | `convex/auth.test.ts` | Code request (demo code, hash only stored, 30 s reuse, 5 per hour, live mode refused, `SMS_STATIC_CODE`). Verify: known phone signs in, new phone gets a sign-up token, code works once, five wrong codes burn it (failures persist, no throw), 10-minute expiry. Sign-up token: bad name, unknown, stale, reused, phone registered meanwhile. Tenant rows linked. Session expires 180 days after its last renewal; `renewSession` and writes renew it at most once a day; `auth.me.today` is the stored date. Logout. |
| Guards | `convex/pey/guards.test.ts` | over $100 refused, test CLABE ≠ 0.01 refused, one-centavo mode, empty allow-list blocks all pushes, inactive or foreign account refused |
| Webhook | `convex/pey/webhook.test.ts` | valid, invalid, missing and stale signatures (`t.fetch`). Event dedupe by `webhook-id`. Transaction handled once. Match by `transactionId` and by `codiQrId`. numRef fallback when the attempt has no id yet. QR paid twice gives a hidden duplicate. Unmatched and other_env cases. `bank.account.updated` activates the account. |
| Payment flows | `convex/payments.test.ts` | cobrarAhora (push and QR, QR reuse) and pagarPush through fake Pey, simulated payment to paid, authorization, every refusal code, the live CLABE recheck and a 503 with a stubbed live client, receipts without CLABE or phones, `auth.me.fakePey`. Attempt states. Expiry after 10 min (QR). A late webhook after expiry still pays. |
| Jobs | `convex/jobs.test.ts` | midnight creates charges once (run twice), marks late after grace, expires attempts, sets `today`. 08:07 sends the due and reminder pushes exactly once, and respects the allow-list. |
| Bank accounts | `convex/bankAccounts.test.ts` | register, then PENDING, then poll to ERROR or ACTIVE. Webhook activation. Duplicate CLABE refused unless the earlier copy failed; `failureCode` and `activeLeaseCount` in `listMine`; a throwing registration call and the 10-minute sweep fail the row; a fake account on a live deployment reads as ERROR and blocks leases, requests and late marking. |
| Privacy and authz | `convex/privacy.test.ts` | landlord queries have no `score` field. `/t` projection has no score. Report projection has no phone, landlord or declared data. Cross-landlord and cross-tenant access throws. Expired and revoked links return null. |
| Links and invites | `convex/links.test.ts`, `convex/invites.test.ts` | regenerate revokes the old link (also after the lease ends), 30-day share expiry, consent required, `reports.sample` = 83.0; invite create/accept/decline/revoke/expiry, accept creates unit, tenant, lease, link and charge |
| Tenant web page | `convex/tenantPage.test.ts` | projection, oldest unpaid charge first, QR reuse and live payment, push to the tenant row's phone, other leases' charges and attempts refused, ended-lease rule, revoked token |
| Otros cobros | `convex/extras.test.ts`, `web/app/t/[token]/tenant-view.test.tsx` ("otros cobros"), `ios/RentacuentaCore/Tests/RentacuentaCoreTests/ExtraChargesTests.swift` | create and delete rules and refusals, rent uniqueness and `syncCurrentCharge` ignore extras, no 08:07 pushes but late after grace, concept and numRef of their own, fake Pey push and webhook by numRef, every list, score unchanged, the tenant page's "Otros cobros"; on iOS the "Nuevo cobro" steps and limits, Cobros totals and labels, "Eliminar cobro", the tenant's rows and receipts |
| Declared payments | `convex/declared.test.ts` | "Pagado · sin CoDi®" in every list, refusals (future date, CoDi®-paid, open request, other people), undo to scheduled, late or expired |
| Tenant edits | `convex/tenants.test.ts` | `tenants.update` re-links the row to the new celular's account, refusals |
| Demo score | `convex/demo.test.ts` | seed gives 79.8 through `score.mine` and the seeded share link; `cobrarAhora` + simulated payment on the due date gives 83.0; one day late gives 82.9 |
| iOS Core | `ios/Packages/RentacuentaCore/Tests/…` (`swift test`) | Money formatting, Double → centavos, DTO decoding fixtures, badge mapping, validators (CLABE check digit), phone sign-in view model (wrong-code countdown, expiry, new vs known phone), QR countdown, ReceiptModel includes the CFDI text, view models against FakeBackend; `PuntajeTests.swift`: `score.mine` with `history`/`nextStep` and `reports.sample` decoding, next-step copy, chart point mapping and summary, FakeAPI's port of `scoreHistory`/`nextChargeFor`/`scoreOutlook`, and the Puntaje view model's three states, report preview and links |
| Avisos | `convex/push.test.ts`, `ios/RentacuentaCore/Tests/RentacuentaCoreTests/AvisosTests.swift` | register, upsert and move between accounts, unregister only one's own; payment received once per charge (none for declared), due tomorrow at 09:00 only for unpaid active rentals, late to both at 09:00 and skipped when paid meanwhile, new charge, and a deleted extra not delivered; nobody without a device; fake mode; APNs payload and dead tokens deleted, other tokens kept on a failure; `sendTest` dev only (`convex/jobs.test.ts` checks the five crons). On iOS: the token hex, the build's environment, the sheet's copy per role and once-per-install rule, the Cuenta row's action, registration on sign-in and unregistration on logout, tap routing |
| Web | `web`: `npm run typecheck` (`tsc --noEmit`), `npm run lint` (ESLint CLI) | types against `convex/_generated/api`, lint clean |

Vitest config: `environment: "edge-runtime"`, with `convex-test`, `vitest` and `@edge-runtime/vm` as dev dependencies (https://docs.convex.dev/testing/convex-test).

### Layer 2: validator agents after each milestone
- iOS in the simulator with AXe: sign in, Cobros list, "Cobrar ahora" with a fake payment that turns the row green, tenant "Pagar" QR, share link, Dynamic Type at the largest size.
- Web with agent-browser: `/`, `/r/ejemplo` (83.0 Excelente visible, OG tags present), `/t/<dev token>`, an expired or revoked `/r` link, and the 3100 port.
- Real Pey at 0.01: register the test CLABE, send a push to an allow-listed phone, create and pay a QR, and confirm the webhook is matched and the charge is paid. Run against dev with a second key, or against prod in the single-key fallback.

### Layer 3: Roberto
One live 0.01 payment approved and observed at the end of milestones 2, 3 and 4 (the last one on prod, after `demo.reset`).

---

## 13. Assumptions to confirm and open risks

### Assumptions (chosen defaults)
1. **Charge amount on stage**: Ana's lease is $12,500, but the guard caps requests at $100 and one-centavo mode is on. So on a live deployment the demo live charge is stored as 1 centavo (`demoLive`) and shown as "$0.01 (demo)". In fake mode (dev) it keeps the full rent, because fake Pey moves no money. Seeded history charges are $12,500. In general, real rent above $100 cannot be charged until the cap is lifted after the hackathon.
2. **Seeded payments count in the score**: they count as CoDi®-confirmed, and are flagged `seeded`. The flag is visible in the admin and dev views, not on the lender report.
3. **Late** (confirmed 2026-11-17) means unpaid after due + 3 days of grace, matching the score's on-time rule. It does not mean unpaid after the due day.
4. **Declared months**: they are excluded from the score entirely, neither helping nor hurting it, even if the month had already counted as unpaid. The landlord can undo a declaration.
5. **Days late**: counted from the due date, capped at 15 per month. An unpaid counted month counts as 15. Rounding is half-up to 1 decimal, and the demo numbers depend on it.
6. **Push expiration**: 600 s by default, set by `PEY_PUSH_EXPIRATION_SECONDS`. Raise it for the 08:07 pushes once Pey confirms the maximum.
7. **numRef**: one per charge (not per attempt), so the fallback match finds the charge and duplicates are detected.
8. **Underpayment**: an amount lower than the charge is recorded and does not mark the charge paid. An overpayment marks it paid.
9. **Invite page**: invites need a public page at `/i/[token]`, which is not in the decisions' route list. The landlord accepts in the iOS app, where pending invites are also matched by the phone they signed in with. The invite expires after 14 days.
10. **Stored link tokens**: tenant, share and invite tokens are stored raw (128-bit) so links can be shown again. Session tokens are stored hashed.
11. **Score scope** (confirmed 2026-11-17): the score spans all of the tenant's leases across landlords.
12. **Lender report content** (confirmed 2026-11-17): no unit address, and the tenant's full name is shown.
13. **Platform targets** (confirmed 2026-11-17): iOS 18 minimum deployment target. Bundle id `com.rentacuenta.app`, from Roberto's domain rentacuenta.com.
14. **Concept text**: the CoDi® concept is kept to 40 characters or fewer. Pey does not document a limit.
15. **Due dates**: `dueDay` 29-31 is clamped to the month's last day. The demo reset sets the due day to the demo day.
16. **Allow-list storage**: the allow-list lives in a table written only by internal functions, not in an environment variable.
17. **Sign-up**: phone plus SMS code (2026-11-19, replacing phone plus PIN). The demo runs in static SMS mode, where one fixed code works for every phone, so ownership of the phone is not really checked until `SMS_MODE=live` has a provider. A tenant row is linked to whoever registers that phone first.
18. **Paying an ended lease** (milestone 2): `pagarPush` accepts a charge of an ended lease when the charge is due on or before the lease's end date, following the 2026-11-20 lease-end decision; `cobrarAhora` requires an active lease. The 08:07 job skips ended leases.
19. **QR reuse**: an open QR is one that is `created` or `pending` with `expiresAt` in the future. A pending QR whose `expiresAt` has passed (but whose `expireAttempt` has not run yet) no longer blocks a new one.
20. **Score input** (milestone 3): every charge of every tenant row linked to the user, including ended leases, counted purely by dates as section 7 defines. An unpaid month counts as 15 days late once grace ends even when the midnight job left it un-`late` (lease ended, or the landlord's account was not ACTIVE).
21. **Empty reports**: `shareLinks.create` refuses (`SIN_HISTORIAL`) while no month counts, so a lender never gets an empty report. A link whose history later empties (for example the landlord changed the tenant's celular) shows a null score with "En construcción".
22. **Declaring with an open request**: refused (`SOLICITUD_PENDIENTE`) for push and QR alike, so a CoDi® payment can't land on a declared charge through a request already sent.
23. **Tenant page current charge**: the oldest unpaid charge the tenant can still pay (overdue first), else the newest charge. The page can pay any unpaid charge of its lease by id.
24. **Invite start date**: `invites.create` accepts the earliest start a lease could have today or any later date up to a year ahead; `invites.accept` moves a start date that has passed to the earliest allowed on the day of acceptance.
25. **Changing a tenant's celular** (`tenants.update`) moves the rental, and its months in the score, to the account holding the new number, if any; the old number's owner stops seeing it.
26. **Lender report name**: the tenant's own account name (`users.name`), not the landlord's record of it.

### Open risks
- **Day-1 runtime checks (resolved 2026-11-17)**: `crypto.subtle.deriveBits` (PBKDF2-SHA256, 100,000 iterations) and `crypto.getRandomValues` both work inside Convex mutations, in convex-test and on the cloud dev deployment (`internal.diagnostics.cryptoCheck`; about 20 ms per hash on the cloud, measured by `internal.diagnostics.cryptoTiming`, and salts differ between runs). Hashing stays in the `logIn` mutation; the action fallback is not needed.
- **Webhook retries**: Pey does not document retry behavior. A 500 might never be retried. The 3-hourly poll covers bank accounts but not payments. A manual `GET /transaction/:id` reconciliation tool may be worth adding if events go missing.
- **Fees in the amount**: `Get Transaction` shows `amountBreakdown.fee` and `applicationFee`. If Pey ever adds a fee to CoDi® amounts, the webhook `amount` could exceed the charge. With the current rule (amount at least the charge) that is harmless.
- **Third-party CLABEs**: these need Pey's written authorization (open item). Without it, Roberto is the only landlord. The code path is identical.
- **One key only**: dev cannot do live tests, and all real tests hit prod.
- **Test CLABE**: money sent to it is not refunded. That is acceptable at 0.01.
- **Swift numbers**: ConvexMobile number decoding is the main client gotcha. Verify decoding with a real dev deployment in milestone 1.
- **Next.js server rendering**: Convex's support for it is beta. If `preloadQuery` causes trouble, `/t/[token]` falls back to plain `fetchQuery` plus a short client poll.
- **Demo timing**: the stage payment must land on the due date (Mexico City). If it lands on the next day, the score reads 82.9.
- **Vercel Node version**: Vercel defaults to Node 26. Forgetting `engines.node = 24.x` silently changes the runtime.

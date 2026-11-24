import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";

export const peyMode = v.union(v.literal("fake"), v.literal("live"));
export const bankAccountStatus = v.union(
  v.literal("REGISTERING"),
  v.literal("REGISTER_FAILED"),
  v.literal("PENDING"),
  v.literal("PROCESSING"),
  v.literal("ACTIVE"),
  v.literal("ERROR"),
);
export const peyCodiStatus = v.union(
  v.literal("PENDING"),
  v.literal("PROCESSING"),
  v.literal("ACTIVE"),
  v.literal("ERROR"),
);
export const entity = v.union(v.literal("PERSON"), v.literal("BUSINESS"));
export const chargeStatus = v.union(
  v.literal("scheduled"),
  v.literal("sent"),
  v.literal("paid"),
  v.literal("late"),
  v.literal("expired"),
);
/** "Otros cobros": what a one-off charge is for. Its label is stored too ("Agua", or the "Otro" text). */
export const extraCategory = v.union(
  v.literal("deposit"),
  v.literal("maintenance"),
  v.literal("water"),
  v.literal("electricity"),
  v.literal("gas"),
  v.literal("other"),
);
export const attemptStatus = v.union(
  v.literal("created"),
  v.literal("pending"),
  v.literal("paid"),
  v.literal("expired"),
  v.literal("failed"),
);
export const pushEnvironment = v.union(v.literal("development"), v.literal("production"));
export const notificationKind = v.union(
  v.literal("payment_received"),
  v.literal("due_tomorrow"),
  v.literal("late"),
  v.literal("new_charge"),
  v.literal("test"),
);
export const webhookOutcome = v.union(
  v.literal("matched"),
  v.literal("duplicate_event"),
  v.literal("duplicate_payment"),
  v.literal("unmatched"),
  v.literal("other_env"),
  v.literal("bank_account_updated"),
  v.literal("ignored"),
  v.literal("error"),
);

export default defineSchema({
  users: defineTable({
    phone: v.string(),
    name: v.string(),
    // Left over from the PIN login that SMS codes replaced; old rows still carry them.
    pinHash: v.optional(v.string()),
    pinSalt: v.optional(v.string()),
    pinIterations: v.optional(v.number()),
    failedPinCount: v.optional(v.number()),
    lockLevel: v.optional(v.number()),
    lockedUntil: v.optional(v.number()),
    // Left over from the landlord/tenant mode switch the single home replaced.
    lastMode: v.optional(v.union(v.literal("landlord"), v.literal("tenant"))),
    createdAt: v.number(),
    seeded: v.optional(v.boolean()),
  })
    .index("by_phone", ["phone"])
    .index("by_seeded", ["seeded"]),

  sms_codes: defineTable({
    phone: v.string(),
    codeHash: v.string(),
    createdAt: v.number(),
    expiresAt: v.number(),
    attempts: v.number(),
    verifiedAt: v.optional(v.number()),
    /** Set when a verified phone has no account yet; completeSignUp redeems it. */
    signupTokenHash: v.optional(v.string()),
    usedAt: v.optional(v.number()),
  })
    .index("by_phone", ["phone", "createdAt"])
    .index("by_signup_token", ["signupTokenHash"]),

  sessions: defineTable({
    userId: v.id("users"),
    tokenHash: v.string(),
    createdAt: v.number(),
    expiresAt: v.number(),
    lastUsedAt: v.number(),
    deviceLabel: v.optional(v.string()),
  })
    .index("by_token_hash", ["tokenHash"])
    .index("by_user", ["userId"]),

  bank_accounts: defineTable({
    landlordId: v.id("users"),
    peyBankAccountId: v.optional(v.string()),
    alias: v.string(),
    holderName: v.string(),
    entity,
    clabe: v.string(),
    status: bankAccountStatus,
    errorMessage: v.optional(v.string()),
    isPeyTestAccount: v.boolean(),
    mode: peyMode,
    lastCheckedAt: v.optional(v.number()),
    activatedAt: v.optional(v.number()),
    createdAt: v.number(),
    seeded: v.optional(v.boolean()),
  })
    .index("by_landlord", ["landlordId"])
    .index("by_pey_id", ["peyBankAccountId"])
    .index("by_status", ["status"]),

  units: defineTable({
    landlordId: v.id("users"),
    label: v.string(),
    address: v.optional(v.string()),
    archivedAt: v.optional(v.number()),
    createdAt: v.number(),
    seeded: v.optional(v.boolean()),
  }).index("by_landlord", ["landlordId"]),

  tenants: defineTable({
    landlordId: v.id("users"),
    name: v.string(),
    phone: v.string(),
    userId: v.optional(v.id("users")),
    createdAt: v.number(),
    seeded: v.optional(v.boolean()),
  })
    .index("by_landlord", ["landlordId"])
    .index("by_phone", ["phone"])
    .index("by_user", ["userId"]),

  leases: defineTable({
    landlordId: v.id("users"),
    unitId: v.id("units"),
    tenantId: v.id("tenants"),
    bankAccountId: v.id("bank_accounts"),
    rentCentavos: v.number(),
    dueDay: v.number(),
    startDate: v.string(),
    endDate: v.optional(v.string()),
    status: v.union(v.literal("active"), v.literal("ended")),
    createdFrom: v.union(v.literal("landlord"), v.literal("invite")),
    seeded: v.optional(v.boolean()),
  })
    .index("by_landlord", ["landlordId"])
    .index("by_tenant", ["tenantId"])
    .index("by_status", ["status"]),

  charges: defineTable({
    leaseId: v.id("leases"),
    landlordId: v.id("users"),
    tenantId: v.id("tenants"),
    /** Missing on monthly rent; "extra" for a one-off charge, which never counts toward the score. */
    kind: v.optional(v.union(v.literal("rent"), v.literal("extra"))),
    category: v.optional(extraCategory),
    label: v.optional(v.string()),
    period: v.string(),
    dueDate: v.string(),
    graceEndDate: v.string(),
    amountCentavos: v.number(),
    numRef: v.string(),
    status: chargeStatus,
    paidVia: v.optional(v.union(v.literal("codi"), v.literal("declared"))),
    paidAt: v.optional(v.number()),
    paidDate: v.optional(v.string()),
    daysLate: v.optional(v.number()),
    paidPaymentId: v.optional(v.id("payments")),
    autoDuePushAt: v.optional(v.number()),
    autoReminderPushAt: v.optional(v.number()),
    demoLive: v.optional(v.boolean()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_lease_period", ["leaseId", "period"])
    .index("by_landlord_period", ["landlordId", "period"])
    .index("by_landlord_status_period", ["landlordId", "status", "period"])
    .index("by_tenant", ["tenantId", "dueDate"])
    .index("by_status_due", ["status", "dueDate"])
    .index("by_due", ["dueDate"])
    .index("by_num_ref", ["numRef"]),

  payment_attempts: defineTable({
    chargeId: v.id("charges"),
    kind: v.union(v.literal("push"), v.literal("qr")),
    initiatedBy: v.union(
      v.literal("landlord"),
      v.literal("tenant_app"),
      v.literal("tenant_web"),
      v.literal("cron_due"),
      v.literal("cron_reminder"),
    ),
    initiatedByUserId: v.optional(v.id("users")),
    phone: v.optional(v.string()),
    amountCentavos: v.number(),
    numRef: v.string(),
    status: attemptStatus,
    peyTransactionId: v.optional(v.string()),
    peyCodiId: v.optional(v.string()),
    peyQrId: v.optional(v.string()),
    qrString: v.optional(v.string()),
    expirationSeconds: v.number(),
    expiresAt: v.optional(v.number()),
    failureCode: v.optional(v.string()),
    failureMessage: v.optional(v.string()),
    peyRequestId: v.optional(v.string()),
    mode: peyMode,
    createdAt: v.number(),
    sentAt: v.optional(v.number()),
    paidAt: v.optional(v.number()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_charge", ["chargeId", "createdAt"])
    .index("by_pey_tx", ["peyTransactionId"])
    .index("by_pey_qr", ["peyQrId"])
    .index("by_status_expires", ["status", "expiresAt"]),

  payments: defineTable({
    peyTransactionId: v.string(),
    chargeId: v.optional(v.id("charges")),
    attemptId: v.optional(v.id("payment_attempts")),
    type: v.union(
      v.literal("codi.pn.payment_received"),
      v.literal("codi.qr.payment_received"),
      v.literal("seed"),
    ),
    amountCentavos: v.number(),
    datePaid: v.number(),
    matchedBy: v.union(v.literal("pey_id"), v.literal("num_ref"), v.literal("none")),
    isDuplicate: v.boolean(),
    amountMismatch: v.boolean(),
    trackingKey: v.optional(v.string()),
    bankAccountPeyId: v.optional(v.string()),
    webhookEventId: v.optional(v.id("webhook_events")),
    seeded: v.optional(v.boolean()),
  })
    .index("by_pey_tx", ["peyTransactionId"])
    .index("by_charge", ["chargeId"]),

  webhook_events: defineTable({
    webhookId: v.string(),
    type: v.string(),
    receivedAt: v.number(),
    rawBody: v.string(),
    outcome: webhookOutcome,
    peyTransactionId: v.optional(v.string()),
    paymentId: v.optional(v.id("payments")),
    simulated: v.boolean(),
  })
    .index("by_webhook_id", ["webhookId"])
    .index("by_pey_tx", ["peyTransactionId"]),

  declared_payments: defineTable({
    chargeId: v.id("charges"),
    leaseId: v.id("leases"),
    landlordId: v.id("users"),
    paidDate: v.string(),
    amountCentavos: v.number(),
    method: v.union(v.literal("efectivo"), v.literal("transferencia"), v.literal("otro")),
    note: v.optional(v.string()),
    declaredAt: v.number(),
    undoneAt: v.optional(v.number()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_charge", ["chargeId"])
    .index("by_lease", ["leaseId"]),

  tenant_links: defineTable({
    tenantId: v.id("tenants"),
    leaseId: v.id("leases"),
    token: v.string(),
    createdByUserId: v.id("users"),
    createdAt: v.number(),
    revokedAt: v.optional(v.number()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_token", ["token"])
    .index("by_tenant", ["tenantId"]),

  share_links: defineTable({
    tenantUserId: v.id("users"),
    token: v.string(),
    label: v.optional(v.string()),
    consentAt: v.number(),
    consentTextVersion: v.string(),
    createdAt: v.number(),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
    viewCount: v.number(),
    lastViewedAt: v.optional(v.number()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_token", ["token"])
    .index("by_tenant_user", ["tenantUserId"]),

  invites: defineTable({
    fromUserId: v.id("users"),
    landlordPhone: v.string(),
    landlordName: v.optional(v.string()),
    unitLabel: v.string(),
    rentCentavos: v.number(),
    dueDay: v.number(),
    startDate: v.string(),
    token: v.string(),
    status: v.union(
      v.literal("pending"),
      v.literal("accepted"),
      v.literal("declined"),
      v.literal("revoked"),
      v.literal("expired"),
    ),
    createdAt: v.number(),
    expiresAt: v.number(),
    acceptedByUserId: v.optional(v.id("users")),
    leaseId: v.optional(v.id("leases")),
    respondedAt: v.optional(v.number()),
    seeded: v.optional(v.boolean()),
  })
    .index("by_token", ["token"])
    .index("by_landlord_phone", ["landlordPhone", "status"])
    .index("by_from", ["fromUserId"]),

  allowed_phones: defineTable({
    phone: v.string(),
    label: v.string(),
    addedAt: v.number(),
  }).index("by_phone", ["phone"]),

  /** One row per device (APNs token), owned by the person signed in on it. */
  push_tokens: defineTable({
    userId: v.id("users"),
    token: v.string(),
    environment: pushEnvironment,
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_token", ["token"])
    .index("by_user", ["userId"]),

  /** "Avisos": every notification queued, at most one per (kind, charge, person), with its outcome. */
  notifications: defineTable({
    kind: notificationKind,
    userId: v.id("users"),
    role: v.optional(v.union(v.literal("landlord"), v.literal("tenant"))),
    chargeId: v.optional(v.id("charges")),
    title: v.string(),
    body: v.string(),
    status: v.union(
      v.literal("queued"),
      v.literal("sent"),
      v.literal("fake"),
      v.literal("failed"),
      v.literal("skipped"),
    ),
    detail: v.optional(v.string()),
    tokenCount: v.optional(v.number()),
    sentCount: v.optional(v.number()),
    createdAt: v.number(),
    deliverAt: v.optional(v.number()),
    deliveredAt: v.optional(v.number()),
  })
    .index("by_kind_charge_user", ["kind", "chargeId", "userId"])
    .index("by_user", ["userId", "createdAt"]),

  app_state: defineTable({
    key: v.string(),
    value: v.string(),
    updatedAt: v.number(),
  }).index("by_key", ["key"]),
});

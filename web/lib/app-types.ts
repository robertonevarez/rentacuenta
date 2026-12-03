/**
 * Wire shapes of the signed-in functions, written from ios/RentacuentaCore (Models.swift, Payments.swift,
 * Score.swift, Sharing.swift, Invites.swift, Declared.swift) and the Python backend. Instants are
 * milliseconds since the epoch.
 */
export type ChargeStatus = "scheduled" | "sent" | "paid" | "late" | "expired";
export type AttemptKind = "push" | "qr";
export type AttemptStatus = "created" | "pending" | "paid" | "expired" | "failed";

export type UserSummary = { _id: string; phone: string; name: string };
export type AuthSuccess = { sessionToken: string; user: UserSummary };
export type CodeRequest = { isNewUser: boolean; resendAfterMs?: number; demoCode?: string };
export type VerifyOutcome =
  | ({ ok: true; status: "signedIn" } & AuthSuccess)
  | { ok: true; status: "needsName"; signupToken: string }
  | { ok: false; reason: string; attemptsLeft?: number };
export type DemoAccount = { name: string; phone: string; role: "arrendador" | "inquilino" | "sin_rentas"; detail: string };

export type PendingInvite = {
  _id: string;
  fromName: string;
  unitLabel: string;
  rentCentavos: number;
  dueDay: number;
  startDate: string;
};
export type MeInfo = {
  user: UserSummary;
  isLandlord: boolean;
  isTenant: boolean;
  pendingInvites: PendingInvite[];
  sentInvitesTotal: number;
  sentInvitesPending: number;
  fakePey: boolean;
  today?: string;
};

export type AttemptSummary = { _id: string; kind: AttemptKind; status: AttemptStatus; expiresAt?: number };
export type ChargeRow = {
  _id: string;
  leaseId: string;
  unitLabel: string;
  tenantName: string;
  period: string;
  dueDate: string;
  amountCentavos: number;
  status: ChargeStatus;
  paidVia?: "codi" | "declared";
  paidDate?: string;
  badge: string;
  latestAttempt: AttemptSummary | null;
  leaseEnded: boolean;
  kind: "rent" | "extra";
  label?: string;
};
export type ChargesPage = { today: string; period: string; rows: ChargeRow[]; overdue: ChargeRow[]; hasHistory: boolean };
export type HistoryMonth = {
  period: string;
  collectedCentavos: number;
  dueCentavos: number;
  chargeCount: number;
  paidCount: number;
  lateCount: number;
};
export type ChargeHistory = { today: string; period: string; months: HistoryMonth[]; years?: unknown };

export type UnitItem = { _id: string; label: string; address?: string; archivedAt?: number; activeLeaseId?: string | null };
export type TenantItem = { _id: string; name: string; phone: string; hasAccount: boolean; activeLeaseIds: string[] };
export type BankStatus = "REGISTERING" | "REGISTER_FAILED" | "PENDING" | "PROCESSING" | "ACTIVE" | "ERROR";
export type BankAccount = {
  _id: string;
  alias: string;
  holderName: string;
  entity: "PERSON" | "BUSINESS";
  clabe: string;
  status: BankStatus;
  failureCode?: string;
  activeLeaseCount: number;
  isPeyTestAccount?: boolean;
};
export type LeaseItem = {
  _id: string;
  unitId: string;
  unitLabel: string;
  tenantId: string;
  tenantName: string;
  tenantPhone: string;
  bankAccountId: string;
  bankAccountAlias: string;
  bankAccountStatus?: BankStatus;
  rentCentavos: number;
  dueDay: number;
  startDate: string;
  endDate?: string;
  status: string;
};
export type LeaseCharge = {
  _id: string;
  period: string;
  dueDate: string;
  amountCentavos: number;
  status: ChargeStatus;
  paidVia?: "codi" | "declared";
  paidDate?: string;
  latestAttempt: AttemptSummary | null;
  payable: boolean;
  kind: "rent" | "extra";
  label?: string;
};
export type TenantRental = {
  leaseId: string;
  unitLabel: string;
  landlordName: string;
  rentCentavos: number;
  dueDay: number;
  startDate: string;
  endDate?: string;
  status: string;
  charges: LeaseCharge[];
};

export type PaymentAttempt = {
  _id: string;
  kind: AttemptKind;
  status: AttemptStatus;
  qrString?: string;
  expiresAt?: number;
  failureCode?: string;
  amountCentavos: number;
  chargeId: string;
  chargeStatus?: ChargeStatus;
  tenantName: string;
  unitLabel: string;
  paidAt?: number;
};
export type Receipt = {
  folio: string;
  landlordName: string;
  tenantName: string;
  unitLabel: string;
  period: string;
  periodLabel: string;
  amountCentavos: number;
  paidAt?: number;
  paidDate: string;
  paidVia: string;
  dueDate: string;
  daysLate?: number;
  trackingKey?: string;
  codiFolio?: string;
  kind: "rent" | "extra";
  concept?: string;
};
export type ChargeDetail = ChargeRow & {
  leaseActive: boolean;
  graceEndDate: string;
  daysLate?: number;
  declared?: { paidDate: string; method: string; note?: string; declaredAt: number } | null;
};

import type { ScoreComponent } from "./types";

export type ScoreMonth = {
  period: string;
  periodLabel: string;
  dueDate: string;
  paidDate?: string;
  paid: boolean;
  onTime: boolean;
  daysLate: number;
  amountCentavos: number;
};
/** The score after each counted month, oldest first (`score.mine` history). */
export type ScoreHistoryPoint = { period: string; periodLabel?: string; score: number; tier: string };
export type MyScore = {
  today: string;
  history?: ScoreHistoryPoint[];
  hasRentals: boolean;
  score: number | null;
  tier: string;
  monthsCounted: number;
  onTimeMonths: number;
  streakMonths: number;
  totalDaysLate: number;
  components: ScoreComponent[];
  months: ScoreMonth[];
  nextStep?: {
    period: string;
    periodLabel: string;
    dueDate: string;
    graceEndDate: string;
    amountCentavos: number;
    scoreIfOnTime: number;
    tierIfOnTime: string;
    scoreIfLate: number;
    tierIfLate: string;
  } | null;
};
export type ShareLinkItem = {
  _id: string;
  label?: string;
  token: string;
  url: string;
  status: "active" | "expired" | "revoked";
  createdAt: number;
  expiresAt: number;
  revokedAt?: number;
  viewCount: number;
  lastViewedAt?: number;
};
export type SentInvite = {
  _id: string;
  landlordPhone: string;
  landlordName?: string;
  unitLabel: string;
  rentCentavos: number;
  dueDay: number;
  startDate: string;
  status: string;
  token: string;
  url: string;
  createdAt: number;
  expiresAt: number;
};
export type ReceivedInvite = {
  _id: string;
  fromName: string;
  fromPhone: string;
  unitLabel: string;
  rentCentavos: number;
  dueDay: number;
  startDate: string;
  createdAt: number;
  expiresAt: number;
};
export type TenantLink = { token: string; url: string; createdAt: number };

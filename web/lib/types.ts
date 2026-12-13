/**
 * Wire shapes of the public web functions, written out from the backend sources (aws/lambdas/rc/functions/tenantPage.py,
 * reports.py, invites.py; ported 1:1 from the old Convex functions). Ids are opaque strings.
 */
// eslint-disable-next-line @typescript-eslint/no-unused-vars
export type Id<_Table extends string = string> = string;

export type Tier = "Excelente" | "Bueno" | "En construcción";
export type Badge = "Pagado" | "Pagado · sin CoDi®" | "Pendiente" | "Atrasado";
type ChargeStatus = "scheduled" | "sent" | "paid" | "late" | "expired";
type PaidVia = "codi" | "declared";
type AttemptKind = "push" | "qr";
type AttemptStatus = "created" | "pending" | "paid" | "expired" | "failed";

// reports:byToken, reports:sample
export type ScoreComponent = {
  key: "onTime" | "history" | "streak" | "avgLate";
  label: string;
  points: number;
  maxPoints: number;
  explanation: string;
};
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
export type Report = {
  status: "ok";
  tenantName: string;
  score: number | null;
  tier: Tier;
  monthsCounted: number;
  onTimeMonths: number;
  streakMonths: number;
  totalDaysLate: number;
  components: ScoreComponent[];
  months: ScoreMonth[];
  verifiedNote: string;
  generatedAt: number;
  generatedDate: string;
};
export type ReportResult = Report | { status: "unavailable" };

// tenantPage:get
export type TenantLatestAttempt = {
  _id: Id<"payment_attempts">;
  kind: AttemptKind;
  status: AttemptStatus;
  expiresAt?: number;
  qrString?: string;
} | null;

export type TenantCharge = {
  _id: Id<"charges">;
  period: string;
  periodLabel: string;
  amountCentavos: number;
  dueDate: string;
  status: ChargeStatus;
  paidVia?: PaidVia;
  paidDate?: string;
  badge: Badge;
  payable: boolean;
  latestAttempt: TenantLatestAttempt;
};
export type TenantExtra = {
  _id: Id<"charges">;
  label: string;
  period: string;
  amountCentavos: number;
  dueDate: string;
  status: ChargeStatus;
  badge: Badge;
  latestAttempt: TenantLatestAttempt;
};
export type TenantHistoryItem = {
  _id: Id<"charges">;
  kind: "rent" | "extra";
  label?: string;
  period: string;
  periodLabel: string;
  dueDate: string;
  amountCentavos: number;
  status: ChargeStatus;
  paidVia?: PaidVia;
  paidDate?: string;
  badge: Badge;
};
export type TenantPage = {
  status: "ok";
  tenantFirstName: string;
  unitLabel: string;
  landlordFirstName: string;
  leaseStatus: "active" | "ended";
  rentCentavos: number;
  dueDay: number;
  currentCharge: TenantCharge | null;
  unpaidCount: number;
  extras: TenantExtra[];
  history: TenantHistoryItem[];
};
export type TenantPageResult = TenantPage | { status: "unavailable" };

// tenantPage:attempt (null for anything that is not the link's)
export type TenantAttempt = {
  _id: Id<"payment_attempts">;
  kind: AttemptKind;
  status: AttemptStatus;
  qrString?: string;
  expiresAt?: number;
  failureCode?: string;
  amountCentavos: number;
  chargeId: Id<"charges">;
  chargeStatus: ChargeStatus;
  paidAt?: number;
};

// invites:getPublic
export type InviteResult =
  | { status: "unavailable" }
  | { status: "pending" | "accepted" | "declined"; fromFirstName: string; unitLabel: string; expiresAt: number };

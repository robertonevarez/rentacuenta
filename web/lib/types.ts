import type { FunctionReturnType } from "convex/server";
import type { api } from "../../convex/_generated/api";

/** Wire shapes of the Milestone 3 web functions, taken from the generated Convex API. */
export type ReportResult = FunctionReturnType<typeof api.reports.byToken>;
export type Report = Extract<ReportResult, { status: "ok" }>;
export type ScoreComponent = Report["components"][number];
export type ScoreMonth = Report["months"][number];
export type Tier = Report["tier"];

export type TenantPageResult = FunctionReturnType<typeof api.tenantPage.get>;
export type TenantPage = Extract<TenantPageResult, { status: "ok" }>;
export type TenantCharge = NonNullable<TenantPage["currentCharge"]>;
export type TenantHistoryItem = TenantPage["history"][number];
export type TenantExtra = TenantPage["extras"][number];
export type TenantAttempt = NonNullable<FunctionReturnType<typeof api.tenantPage.attempt>>;
export type Badge = TenantCharge["badge"];

export type InviteResult = FunctionReturnType<typeof api.invites.getPublic>;

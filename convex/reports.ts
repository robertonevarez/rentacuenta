import { v } from "convex/values";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { periodLabel } from "./lib/payments";
import { computeScore, type ScoreCharge, type ScoreResult } from "./lib/score";
import { scoreForUser } from "./lib/tenantScore";
import { shareLinkStatus } from "./lib/links";
import { GRACE_DAYS, addDays, addMonths, dueDateFor, mexicoDate, periodOf } from "./lib/time";

export const VERIFIED_NOTE = "Verificado con CoDi";
export const SAMPLE_TENANT_NAME = "Ana López";

const UNAVAILABLE = { status: "unavailable" as const };

/**
 * The lender projection. Built field by field so nothing else can leak: no phones, landlord, CLABE
 * or bank, address, declared months (computeScore drops them), seeded flags, ids or tracking keys.
 */
function reportView(tenantName: string, result: ScoreResult, generatedAt: number) {
  return {
    status: "ok" as const,
    tenantName,
    score: result.score,
    tier: result.tier,
    monthsCounted: result.monthsCounted,
    onTimeMonths: result.onTimeMonths,
    streakMonths: result.streakMonths,
    totalDaysLate: result.totalDaysLate,
    components: result.components.map((c) => ({
      key: c.key,
      label: c.label,
      points: c.points,
      maxPoints: c.maxPoints,
      explanation: c.explanation,
    })),
    months: result.months.map((m) => ({
      period: m.period,
      periodLabel: periodLabel(m.period),
      dueDate: m.dueDate,
      paidDate: m.paidDate,
      paid: m.paid,
      onTime: m.onTime,
      daysLate: m.daysLate,
      amountCentavos: m.amountCentavos,
    })),
    verifiedNote: VERIFIED_NOTE,
    generatedAt,
    generatedDate: mexicoDate(generatedAt),
  };
}

/** The link if it can be shown: known, not revoked, not expired. Callers never say which check failed. */
async function activeLink(ctx: QueryCtx, token: string) {
  if (!token) return null;
  const link = await ctx.db
    .query("share_links")
    .withIndex("by_token", (q) => q.eq("token", token))
    .unique();
  return link && shareLinkStatus(link, Date.now()) === "active" ? link : null;
}

/** `/r/[token]`: the lender report, or `{ status: "unavailable" }` for an unknown, revoked or expired link. */
export const byToken = query({
  args: { token: v.string() },
  handler: async (ctx, { token }) => {
    const link = await activeLink(ctx, token);
    const user = link ? await ctx.db.get(link.tenantUserId) : null;
    if (!link || !user) return UNAVAILABLE;
    const result = await scoreForUser(ctx, user._id, await storedToday(ctx));
    return reportView(user.name, result, Date.now());
  },
});

/** Counts a view of a valid link. Always returns null, so it reveals nothing about the token. */
export const recordView = mutation({
  args: { token: v.string() },
  handler: async (ctx, { token }) => {
    const link = await activeLink(ctx, token);
    if (link) await ctx.db.patch(link._id, { viewCount: link.viewCount + 1, lastViewedAt: Date.now() });
    return null;
  },
});

/**
 * Ana's history after the demo payment, built in memory relative to today: thirteen months paid
 * through CoDi, the oldest 4 days late and the rest on the due date (the 1st). 83.0 Excelente.
 */
export function sampleCharges(today: string): ScoreCharge[] {
  const current = periodOf(today);
  return Array.from({ length: 13 }, (_, i) => {
    const period = addMonths(current, i - 12);
    const dueDate = dueDateFor(period, 1);
    return {
      period,
      dueDate,
      graceEndDate: addDays(dueDate, GRACE_DAYS),
      amountCentavos: 1_250_000,
      status: "paid" as const,
      paidVia: "codi" as const,
      paidDate: addDays(dueDate, i === 0 ? 4 : 0),
    };
  });
}

/** `/r/ejemplo` and the landing card: a fixed sample report. Reads nothing from the database. */
export const sample = query({
  args: {},
  handler: async () => {
    const now = Date.now();
    const today = mexicoDate(now);
    return reportView(SAMPLE_TENANT_NAME, computeScore(sampleCharges(today), today), now);
  },
});

import { v } from "convex/values";
import { query } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { requireUser } from "./lib/auth";
import { periodLabel } from "./lib/payments";
import { scoreDetailsForUser } from "./lib/tenantScore";

/**
 * "Mi puntaje": the signed-in person's rent score over every charge of every tenant row linked to
 * their account (all landlords, ended leases included). `score` is null until a month counts.
 * `history` is the score after each counted month (oldest first) and `nextStep` what paying the
 * next month on time, or late, would make it (docs/architecture.md section 8).
 */
export const mine = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const today = await storedToday(ctx);
    const result = await scoreDetailsForUser(ctx, user._id, today);
    return {
      today,
      hasRentals: result.hasRentals,
      score: result.score,
      tier: result.tier,
      monthsCounted: result.monthsCounted,
      onTimeMonths: result.onTimeMonths,
      streakMonths: result.streakMonths,
      totalDaysLate: result.totalDaysLate,
      components: result.components,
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
      history: result.history.map((h) => ({
        period: h.period,
        periodLabel: periodLabel(h.period),
        score: h.score,
        tier: h.tier,
      })),
      nextStep: result.nextStep && {
        period: result.nextStep.period,
        periodLabel: periodLabel(result.nextStep.period),
        dueDate: result.nextStep.dueDate,
        graceEndDate: result.nextStep.graceEndDate,
        amountCentavos: result.nextStep.amountCentavos,
        scoreIfOnTime: result.nextStep.scoreIfOnTime,
        tierIfOnTime: result.nextStep.tierIfOnTime,
        scoreIfLate: result.nextStep.scoreIfLate,
        tierIfLate: result.nextStep.tierIfLate,
      },
    };
  },
});

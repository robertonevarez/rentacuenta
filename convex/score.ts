import { v } from "convex/values";
import { query } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { requireUser } from "./lib/auth";
import { periodLabel } from "./lib/payments";
import { scoreForUser } from "./lib/tenantScore";

/**
 * "Mi puntaje": the signed-in person's rent score over every charge of every tenant row linked to
 * their account (all landlords, ended leases included). `score` is null until a month counts.
 */
export const mine = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const today = await storedToday(ctx);
    const result = await scoreForUser(ctx, user._id, today);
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
    };
  },
});

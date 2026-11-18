import { v } from "convex/values";
import { internalMutation, query } from "./_generated/server";
import { requireUser } from "./lib/auth";
import { setState, storedToday } from "./lib/appState";
import { appError } from "./lib/errors";
import { isValidDate } from "./lib/time";

export const today = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    await requireUser(ctx, sessionToken);
    return await storedToday(ctx);
  },
});

export const setToday = internalMutation({
  args: { date: v.string() },
  handler: async (ctx, { date }) => {
    if (!isValidDate(date)) throw appError("DATOS_INVALIDOS");
    await setState(ctx, "today", date);
    return null;
  },
});

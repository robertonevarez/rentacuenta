import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalAction } from "../_generated/server";
import { peyClientFor } from "./client";
import { FAKE_ACTIVATION_DELAY_MS, bankAccountActivatedPayload } from "./fake";

export const registerBankAccount = internalAction({
  args: { bankAccountId: v.id("bank_accounts") },
  handler: async (ctx, { bankAccountId }) => {
    const account = await ctx.runQuery(internal.bankAccounts.getInternal, { bankAccountId });
    if (!account || account.status !== "REGISTERING") return null;
    const client = peyClientFor(account.mode);
    const result = await client.registerBankAccount({
      alias: account.alias,
      name: account.holderName,
      clabe: account.clabe,
      entity: account.entity,
    });
    if (!result.ok) {
      await ctx.runMutation(internal.bankAccounts.applyRegisterResult, {
        bankAccountId,
        result: { ok: false, errorMessage: `${result.type}: ${result.message}` },
      });
      return null;
    }
    await ctx.runMutation(internal.bankAccounts.applyRegisterResult, {
      bankAccountId,
      result: { ok: true, peyBankAccountId: result.id, codiStatus: result.codiStatus },
    });
    if (client.mode === "fake" && result.codiStatus !== "ACTIVE") {
      const body = JSON.stringify(
        bankAccountActivatedPayload({
          peyBankAccountId: result.id,
          holderName: account.holderName,
          clabe: account.clabe,
          entity: account.entity,
        }),
      );
      await ctx.scheduler.runAfter(FAKE_ACTIVATION_DELAY_MS, internal.pey.fake.deliverWebhook, { body });
    }
    return null;
  },
});

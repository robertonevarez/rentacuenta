import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { assertOwned } from "./auth";
import { newUrlToken } from "./crypto";
import { appError } from "./errors";
import { revokeLeaseLinks } from "./links";
import { isValidDate } from "./time";
import { isValidCentavos } from "./validation";

const UNUSABLE_ACCOUNT_STATUSES = new Set(["REGISTER_FAILED", "ERROR"]);

export function validateTerms(rentCentavos: number, dueDay: number, startDate: string, endDate?: string) {
  if (!isValidCentavos(rentCentavos)) throw appError("DATOS_INVALIDOS");
  if (!Number.isInteger(dueDay) || dueDay < 1 || dueDay > 31) throw appError("DATOS_INVALIDOS");
  if (!isValidDate(startDate)) throw appError("DATOS_INVALIDOS");
  if (endDate !== undefined && (!isValidDate(endDate) || endDate < startDate)) {
    throw appError("DATOS_INVALIDOS");
  }
}

export async function usableAccount(ctx: QueryCtx, user: Doc<"users">, bankAccountId: Id<"bank_accounts">) {
  const account = assertOwned(await ctx.db.get(bankAccountId), user);
  if (UNUSABLE_ACCOUNT_STATUSES.has(account.status)) throw appError("CUENTA_NO_VALIDA");
  return account;
}

/** Revokes the lease's open tenant link and inserts a new one. */
export async function createTenantLink(ctx: MutationCtx, lease: Doc<"leases">, userId: Id<"users">) {
  const now = Date.now();
  await revokeLeaseLinks(ctx, lease, now);
  return await ctx.db.insert("tenant_links", {
    tenantId: lease.tenantId,
    leaseId: lease._id,
    token: newUrlToken(),
    createdByUserId: userId,
    createdAt: now,
  });
}

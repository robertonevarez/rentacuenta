import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { isTestClabe, isUnusable } from "./accounts";
import { assertOwned } from "./auth";
import { newUrlToken } from "./crypto";
import { appError } from "./errors";
import { revokeLeaseLinks } from "./links";
import { isValidDate } from "./time";
import { isValidCentavos } from "./validation";

export function validateTerms(rentCentavos: number, dueDay: number, startDate: string, endDate?: string) {
  if (!isValidCentavos(rentCentavos)) throw appError("DATOS_INVALIDOS");
  if (!Number.isInteger(dueDay) || dueDay < 1 || dueDay > 31) throw appError("DATOS_INVALIDOS");
  if (!isValidDate(startDate)) throw appError("DATOS_INVALIDOS");
  if (endDate !== undefined && (!isValidDate(endDate) || endDate < startDate)) {
    throw appError("DATOS_INVALIDOS");
  }
}

/**
 * The caller's account for a lease with this rent. Pey's test CLABE only ever accepts 0.01 pesos
 * for real, so a live test account can't back any other rent (fake accounts move no money and skip
 * the rule, like the request guards).
 */
export async function usableAccount(
  ctx: QueryCtx,
  user: Doc<"users">,
  bankAccountId: Id<"bank_accounts">,
  rentCentavos: number,
) {
  const account = assertOwned(await ctx.db.get(bankAccountId), user);
  if (isUnusable(account)) throw appError("CUENTA_NO_VALIDA");
  if (account.mode === "live" && isTestClabe(account) && rentCentavos !== 1) throw appError("CLABE_DE_PRUEBA");
  return account;
}

/** The tenant may pay the charge: the lease is active, or ended with the charge due on or before its end date (decided 2026-11-20). */
export function leaseAllowsPayment(lease: Pick<Doc<"leases">, "status" | "endDate">, charge: Pick<Doc<"charges">, "dueDate">): boolean {
  if (lease.status === "active") return true;
  return lease.endDate !== undefined && charge.dueDate <= lease.endDate;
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

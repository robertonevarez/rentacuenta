import type { Doc } from "../_generated/dataModel";
import { peyMode } from "./env";
import { PEY_TEST_CLABE } from "./validation";

type Account = Pick<Doc<"bank_accounts">, "status" | "mode" | "errorMessage" | "isPeyTestAccount" | "clabe">;
export type BankAccountStatus = Doc<"bank_accounts">["status"];

/**
 * A row registered with fake Pey while the deployment now runs live Pey never reached a bank:
 * requests on it would go to the fake client and never arrive. It reads as ERROR everywhere
 * (lists, lease guards, late marking) so the landlord adds the CLABE again.
 */
export function isFakeInLive(account: Pick<Account, "mode" | "status">): boolean {
  return account.mode === "fake" && peyMode() === "live" && account.status !== "REGISTER_FAILED";
}

/** The status clients and every rule see; use this instead of `account.status`. */
export function accountStatus(account: Pick<Account, "mode" | "status">): BankAccountStatus {
  return isFakeInLive(account) ? "ERROR" : account.status;
}

export function canReceivePayments(account: Pick<Account, "mode" | "status"> | null | undefined): boolean {
  return account ? accountStatus(account) === "ACTIVE" : false;
}

export function isUnusable(account: Pick<Account, "mode" | "status">): boolean {
  const status = accountStatus(account);
  return status === "REGISTER_FAILED" || status === "ERROR";
}

export function isTestClabe(account: Pick<Account, "isPeyTestAccount" | "clabe">): boolean {
  return account.isPeyTestAccount || account.clabe === PEY_TEST_CLABE;
}

/** Register errors that say nothing about the CLABE itself: trying again may work. */
const NO_ANSWER_TYPES = new Set([
  "NETWORK_ERROR",
  "SERVICE_UNAVAILABLE",
  "REGISTER_TIMEOUT",
  "PEY_NOT_CONFIGURED",
  "INTERNAL_SERVER_ERROR",
]);

export type AccountFailureCode = "CLABE_RECHAZADA" | "SIN_RESPUESTA" | "MODO_PRUEBA";

/**
 * Why a REGISTER_FAILED or ERROR account can't be used, as a code the app explains in Spanish.
 * Pey's raw text never leaves the server.
 */
export function accountFailureCode(account: Account): AccountFailureCode | undefined {
  if (isFakeInLive(account)) return "MODO_PRUEBA";
  if (account.status === "ERROR") return "CLABE_RECHAZADA";
  if (account.status !== "REGISTER_FAILED") return undefined;
  const type = /^([A-Z0-9_]+):/.exec(account.errorMessage ?? "")?.[1];
  if (type && (NO_ANSWER_TYPES.has(type) || /^HTTP_5\d\d$/.test(type))) return "SIN_RESPUESTA";
  return "CLABE_RECHAZADA";
}

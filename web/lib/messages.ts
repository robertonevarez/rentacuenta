import { ConvexError } from "convex/values";

export const GENERIC_ERROR = "Algo salió mal. Intenta de nuevo.";

/** What the tenant page says for each error code of tenantPage.pagarPush and pagarQr. */
const TENANT_PAY_ERRORS: Record<string, string> = {
  NO_ENCONTRADO: "Este enlace ya no está disponible. Pídele a tu arrendador el enlace más reciente.",
  RENTA_TERMINADA: "Esta renta terminó antes de este cobro, así que ya no se puede pagar aquí.",
  YA_PAGADO: "Esta renta ya está pagada.",
  CUENTA_NO_VALIDA: "Por ahora no se puede pagar: la cuenta de tu arrendador no está lista para recibir pagos con CoDi. Avísale.",
  SOLICITUD_PENDIENTE: "Ya hay una solicitud en camino a tu celular. Apruébala en la app de tu banco o espera a que venza.",
  CELULAR_NO_PERMITIDO: "Por ahora solo se puede pagar desde celulares de prueba.",
  MONTO_NO_PERMITIDO: "Por ahora solo se pueden pagar montos de prueba.",
};

export function errorCode(error: unknown): string | null {
  return error instanceof ConvexError && typeof error.data === "string" ? error.data : null;
}

export function tenantPayErrorMessage(error: unknown): string {
  const code = errorCode(error);
  return (code && TENANT_PAY_ERRORS[code]) || GENERIC_ERROR;
}

/** Why a CoDi request failed, from the attempt's failureCode. Pey's own messages are never shown. */
export function attemptFailureMessage(failureCode: string | undefined): string {
  return failureCode === "GUARD_ACCOUNT_NOT_ACTIVE"
    ? "CoDi no aceptó la cuenta de tu arrendador. Avísale."
    : "CoDi no está disponible. Intenta de nuevo.";
}

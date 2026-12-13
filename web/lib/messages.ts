import { RpcError } from "./rpc";

export const GENERIC_ERROR = "Algo salió mal. Intenta de nuevo.";

/** What the tenant page says for each error code of tenantPage.pagarPush and pagarQr. */
const TENANT_PAY_ERRORS: Record<string, string> = {
  NO_ENCONTRADO: "Este enlace ya no está disponible. Pídele a tu arrendador el enlace más reciente.",
  RENTA_TERMINADA: "Esta renta terminó antes de este cobro, así que ya no se puede pagar aquí.",
  YA_PAGADO: "Esta renta ya está pagada.",
  CUENTA_NO_VALIDA: "Por ahora no se puede pagar: la cuenta de tu arrendador no está lista para recibir pagos con CoDi®. Avísale.",
  SOLICITUD_PENDIENTE: "Ya hay una solicitud en camino a tu celular. Apruébala en la app de tu banco o espera a que venza.",
  CELULAR_NO_PERMITIDO: "Por ahora solo se puede pagar desde celulares de prueba.",
  MONTO_NO_PERMITIDO: "Por ahora solo se pueden pagar montos de prueba.",
};

export function errorCode(error: unknown): string | null {
  return error instanceof RpcError ? error.code : null;
}

export function tenantPayErrorMessage(error: unknown): string {
  const code = errorCode(error);
  return (code && TENANT_PAY_ERRORS[code]) || GENERIC_ERROR;
}

/** Why a CoDi® request failed, from the attempt's failureCode. Pey's own messages are never shown. */
export function attemptFailureMessage(failureCode: string | undefined): string {
  return failureCode === "GUARD_ACCOUNT_NOT_ACTIVE"
    ? "CoDi® no aceptó la cuenta de tu arrendador. Avísale."
    : "CoDi® no está disponible. Intenta de nuevo.";
}

/** What the signed-in app says for each error code (ios Messages.forCode); anything else is the generic line. */
const APP_ERRORS: Record<string, string> = {
  NO_AUTORIZADO: "Tu sesión terminó. Vuelve a iniciar sesión.",
  NO_ENCONTRADO: "No encontramos lo que buscas.",
  DATOS_INVALIDOS: "Revisa los datos e intenta de nuevo.",
  TELEFONO_INVALIDO: "El celular lleva 10 dígitos.",
  TELEFONO_REGISTRADO: "Ese celular ya tiene cuenta. Regresa al inicio para entrar.",
  CODIGO_VENCIDO: "El código venció. Pide uno nuevo.",
  DEMASIADOS_CODIGOS: "Pediste demasiados códigos. Espera una hora e intenta de nuevo.",
  SMS_NO_DISPONIBLE: "Por ahora no podemos enviar SMS. Intenta más tarde.",
  CLABE_INVALIDA: "La CLABE no es válida. Revisa los 18 dígitos.",
  CUENTA_NO_VALIDA: "Esa CLABE no se puede usar. Agrega otra.",
  CLABE_REPETIDA: "Ya agregaste esta CLABE.",
  CLABE_DE_PRUEBA: "La CLABE de prueba solo acepta rentas de $0.01.",
  INQUILINO_EXISTE: "Ya tienes un inquilino con ese celular.",
  TELEFONO_PROPIO: "Ese es tu propio celular.",
  UNIDAD_OCUPADA: "Esa propiedad ya tiene una renta activa.",
  YA_PAGADO: "Esta renta ya está pagada.",
  SOLICITUD_PENDIENTE: "Ya hay una solicitud en camino. Espera a que venza.",
  CELULAR_NO_PERMITIDO: "Por ahora solo se puede cobrar a celulares de prueba.",
  MONTO_NO_PERMITIDO: "Por ahora solo se pueden cobrar montos de prueba.",
  RENTA_TERMINADA: "Esta renta ya terminó.",
  CONSENTIMIENTO_REQUERIDO: "Para crear el enlace, acepta la autorización.",
  SIN_HISTORIAL: "Todavía no hay meses de renta que contar.",
  NO_DECLARADO: "Este mes no está marcado como pagado sin CoDi®.",
  INVITACION_NO_DISPONIBLE: "Esta invitación ya no está disponible.",
};

export function appErrorMessage(error: unknown): string {
  const code = errorCode(error);
  return (code && APP_ERRORS[code]) || GENERIC_ERROR;
}

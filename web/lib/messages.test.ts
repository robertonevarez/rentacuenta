import { RpcError } from "./rpc";
import { describe, expect, it } from "vitest";
import { GENERIC_ERROR, attemptFailureMessage, tenantPayErrorMessage } from "./messages";

describe("tenant pay errors", () => {
  it("maps every documented code to friendly Spanish", () => {
    const codes = [
      "NO_ENCONTRADO",
      "RENTA_TERMINADA",
      "YA_PAGADO",
      "CUENTA_NO_VALIDA",
      "SOLICITUD_PENDIENTE",
      "CELULAR_NO_PERMITIDO",
      "MONTO_NO_PERMITIDO",
    ];
    for (const code of codes) {
      const message = tenantPayErrorMessage(new RpcError(code, code));
      expect(message, code).not.toBe(GENERIC_ERROR);
      expect(message, code).not.toContain(code);
    }
    expect(tenantPayErrorMessage(new RpcError("YA_PAGADO", "YA_PAGADO"))).toBe("Esta renta ya está pagada.");
  });

  it("falls back to a generic message for anything else", () => {
    expect(tenantPayErrorMessage(new Error("network"))).toBe(GENERIC_ERROR);
    expect(tenantPayErrorMessage(new RpcError("OTRO", "OTRO"))).toBe(GENERIC_ERROR);
  });

  it("explains failed attempts without Pey's wording", () => {
    expect(attemptFailureMessage("GUARD_ACCOUNT_NOT_ACTIVE")).toContain("cuenta de tu arrendador");
    expect(attemptFailureMessage("SERVICE_UNAVAILABLE")).toBe("CoDi® no está disponible. Intenta de nuevo.");
  });
});

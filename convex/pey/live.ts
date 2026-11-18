import type {
  BankAccountInfo,
  CodiStatus,
  CreatePushInput,
  CreateQrInput,
  PeyClient,
  PeyError,
  PeyResult,
} from "./types";

export const PEY_BASE_URL = "https://api.pey.mx";

type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

export function notConfiguredError(): PeyError {
  return {
    ok: false,
    httpStatus: 0,
    type: "PEY_NOT_CONFIGURED",
    message: "Pey live mode needs PEY_API_KEY",
  };
}

export function makeLiveClient(apiKey: string, fetchImpl: FetchLike = fetch): PeyClient {
  async function call<T>(method: "GET" | "POST", path: string, body?: unknown): Promise<PeyResult<T>> {
    let response: Response;
    try {
      response = await fetchImpl(`${PEY_BASE_URL}${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${apiKey}`,
          Accept: "application/json",
          ...(body === undefined ? {} : { "Content-Type": "application/json" }),
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
    } catch (e) {
      return { ok: false, httpStatus: 0, type: "NETWORK_ERROR", message: String(e) };
    }
    const text = await response.text();
    let json: Record<string, unknown>;
    try {
      json = text ? (JSON.parse(text) as Record<string, unknown>) : {};
    } catch {
      json = {};
    }
    if (!response.ok) {
      const err = (json.error ?? {}) as { message?: string; type?: string; requestId?: string };
      return {
        ok: false,
        httpStatus: response.status,
        type: err.type ?? `HTTP_${response.status}`,
        message: err.message ?? text.slice(0, 200),
        requestId: err.requestId,
      };
    }
    return { ok: true, ...(json as T) };
  }

  return {
    mode: "live",
    registerBankAccount: (input) => call<{ id: string; codiStatus: CodiStatus }>("POST", "/bank-account", input),
    getBankAccount: (id) => call<BankAccountInfo>("GET", `/bank-account/${encodeURIComponent(id)}`),
    createPush: (input: CreatePushInput) =>
      call<{ transactionId: string; codiId: string }>("POST", "/codi/pn", input),
    createQr: (input: CreateQrInput) =>
      call<{ id: string; qrString: string }>("POST", "/codi/qr", { ...input, generateImage: false }),
  };
}

export function makeNotConfiguredClient(): PeyClient {
  const fail = async () => notConfiguredError();
  return {
    mode: "live",
    registerBankAccount: fail,
    getBankAccount: fail,
    createPush: fail,
    createQr: fail,
  };
}

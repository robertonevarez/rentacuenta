import { describe, expect, it, vi } from "vitest";
import { RpcError, apiBase, call } from "./rpc";
import { BACK_OFF_AFTER_MS, FAST_POLL_MS, SLOW_POLL_MS, pollDelay } from "./use-polled-query";

function reply(body: unknown, status = 200) {
  return vi.fn(async () => new Response(typeof body === "string" ? body : JSON.stringify(body), { status }));
}

describe("apiBase", () => {
  it("defaults to the same-origin /api and honours NEXT_PUBLIC_API_URL without a trailing slash", () => {
    expect(apiBase({})).toBe("/api");
    expect(apiBase({ NEXT_PUBLIC_API_URL: " https://x.execute-api.us-east-1.amazonaws.com/prod/ " })).toBe(
      "https://x.execute-api.us-east-1.amazonaws.com/prod",
    );
  });
});

describe("call", () => {
  it("posts the path and args to /rpc and returns the value", async () => {
    const fetch = reply({ status: "success", value: { status: "ok" } });
    const value = await call("tenantPage:get", { token: "t" }, { base: "/api", fetch });
    expect(value).toEqual({ status: "ok" });
    expect(fetch).toHaveBeenCalledWith(
      "/api/rpc",
      expect.objectContaining({ method: "POST", body: JSON.stringify({ path: "tenantPage:get", args: { token: "t" } }) }),
    );
  });

  it("throws an RpcError carrying the app error code", async () => {
    const fetch = reply({ status: "error", errorMessage: "YA_PAGADO", errorData: "YA_PAGADO" });
    const error = (await call("tenantPage:pagarQr", {}, { fetch }).catch((e) => e)) as RpcError;
    expect(error).toBeInstanceOf(RpcError);
    expect(error.code).toBe("YA_PAGADO");
  });

  it("throws a code-less RpcError for server errors, bad bodies and network failures", async () => {
    const serverError = await call("x:y", {}, { fetch: reply({ status: "error", errorMessage: "Server Error" }, 500) }).catch((e) => e);
    expect(serverError).toMatchObject({ code: null, status: 500, message: "Server Error" });
    const html = await call("x:y", {}, { fetch: reply("<html>", 502) }).catch((e) => e);
    expect(html).toMatchObject({ code: null, status: 502 });
    const offline = (await call("x:y", {}, { fetch: vi.fn(async () => Promise.reject(new TypeError("offline"))) }).catch((e) => e)) as RpcError;
    expect(offline).toBeInstanceOf(RpcError);
    expect(offline.code).toBeNull();
  });
});

describe("pollDelay", () => {
  it("polls every 2 s and backs off to 10 s after 5 minutes unchanged", () => {
    expect(pollDelay(0)).toBe(FAST_POLL_MS);
    expect(pollDelay(BACK_OFF_AFTER_MS - 1)).toBe(FAST_POLL_MS);
    expect(pollDelay(BACK_OFF_AFTER_MS)).toBe(SLOW_POLL_MS);
  });
});

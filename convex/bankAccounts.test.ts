import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { PEY_TEST_CLABE } from "./lib/validation";
import { FAKE_ACTIVATION_DELAY_MS } from "./pey/fake";
import { testEnv } from "./test.env";
import {
  VALID_CLABE,
  chargeForLease,
  landlordWithLease,
  makeClabe,
  routeFetchToTest,
  setup,
  signUp,
  type TestConvex,
} from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete testEnv.PEY_MODE;
  delete testEnv.PEY_API_KEY;
});

let clabeCounter = 0;
/** A different valid CLABE on each call, since one person can't add the same CLABE twice. */
function nextClabe(): string {
  clabeCounter++;
  return makeClabe(`0021807${String(clabeCounter).padStart(10, "0")}`);
}

async function register(t: TestConvex, token: string, clabe = nextClabe()) {
  return await t.mutation(api.bankAccounts.register, {
    sessionToken: token,
    alias: "Mi cuenta",
    holderName: "Roberto Nevarez",
    clabe,
    entity: "PERSON",
  });
}

/** Runs functions scheduled to run now, leaving later ones (like the 30 s fake activation) queued. */
async function runDueNow(t: TestConvex) {
  vi.runOnlyPendingTimers();
  await t.finishInProgressScheduledFunctions();
}

const account = (t: TestConvex, id: Id<"bank_accounts">) => t.run((ctx) => ctx.db.get(id));

function jsonResponse(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

describe("register CLABE", () => {
  test("invalid CLABE is refused before anything is stored", async () => {
    const t = setup();
    const user = await signUp(t);
    await expect(register(t, user.token, "012180015826225710")).rejects.toThrow("CLABE_INVALIDA");
    await expect(register(t, user.token, "1234")).rejects.toThrow("CLABE_INVALIDA");
    expect(await t.run((ctx) => ctx.db.query("bank_accounts").collect())).toHaveLength(0);
  });

  test("fake mode: REGISTERING -> PENDING -> ACTIVE via a signed simulated webhook", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const user = await signUp(t);
    const id = await register(t, user.token, PEY_TEST_CLABE);
    expect(await account(t, id)).toMatchObject({ status: "REGISTERING", mode: "fake", isPeyTestAccount: true });

    await runDueNow(t);
    const pending = await account(t, id);
    expect(pending!.status).toBe("PENDING");
    expect(pending!.peyBankAccountId).toMatch(/^fake_[0-9A-Z]{26}$/);

    vi.advanceTimersByTime(FAKE_ACTIVATION_DELAY_MS);
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect((await account(t, id))!.status).toBe("ACTIVE");
    const events = await t.run((ctx) => ctx.db.query("webhook_events").collect());
    expect(events).toHaveLength(1);
    expect(events[0]).toMatchObject({ type: "bank.account.updated", simulated: true, outcome: "bank_account_updated" });

    const listed = await t.query(api.bankAccounts.listMine, { sessionToken: user.token });
    expect(listed.map((a) => a.status)).toEqual(["ACTIVE"]);
  });

  test("fake mode poll activates after 30 s even without the webhook", async () => {
    const t = setup();
    const user = await signUp(t);
    const id = await register(t, user.token);
    await runDueNow(t);
    expect(await t.action(internal.bankAccounts.pollPending, {})).toEqual({ checked: 1, total: 1 });
    expect((await account(t, id))!.status).toBe("PENDING");
    vi.setSystemTime(NOW + FAKE_ACTIVATION_DELAY_MS + 1000);
    await t.action(internal.bankAccounts.pollPending, {});
    expect((await account(t, id))!.status).toBe("ACTIVE");
  });

  test("live mode without an API key fails closed and makes no request", async () => {
    const t = setup();
    const fetchSpy = vi.fn();
    vi.stubGlobal("fetch", fetchSpy);
    testEnv.PEY_MODE = "live";
    const user = await signUp(t);
    const id = await register(t, user.token);
    await runDueNow(t);
    expect(await account(t, id)).toMatchObject({ status: "REGISTER_FAILED", mode: "live" });
    expect((await account(t, id))!.errorMessage).toContain("PEY_NOT_CONFIGURED");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  test("live client (stubbed): Pey 400 -> REGISTER_FAILED; poll ERROR, 404 and 503 handling", async () => {
    const t = setup();
    testEnv.PEY_MODE = "live";
    testEnv.PEY_API_KEY = "test-key-not-real";
    const calls: string[] = [];
    const responses: Record<string, Response> = {};
    vi.stubGlobal("fetch", async (url: string, init?: RequestInit) => {
      calls.push(`${init?.method} ${url}`);
      expect(new Headers(init?.headers).get("authorization")).toBe("Bearer test-key-not-real");
      const key = `${init?.method} ${new URL(url).pathname}`;
      return responses[key] ?? jsonResponse(500, { error: { type: "INTERNAL_SERVER_ERROR", message: "x" } });
    });
    const user = await signUp(t);

    responses["POST /bank-account"] = jsonResponse(400, {
      error: { message: "clabe is not valid", type: "INVALID_CLABE", requestId: "r1" },
    });
    const failed = await register(t, user.token);
    await runDueNow(t);
    expect((await account(t, failed))!.status).toBe("REGISTER_FAILED");

    const ids = ["01AAAAAAAAAAAAAAAAAAAAAAA1", "01AAAAAAAAAAAAAAAAAAAAAAA2", "01AAAAAAAAAAAAAAAAAAAAAAA3"];
    const rows: Id<"bank_accounts">[] = [];
    for (const peyId of ids) {
      responses["POST /bank-account"] = jsonResponse(200, { id: peyId, codiStatus: "PENDING" });
      rows.push(await register(t, user.token));
      await runDueNow(t);
    }
    responses[`GET /bank-account/${ids[0]}`] = jsonResponse(200, {
      id: ids[0],
      codiStatus: "ERROR",
      errorMessage: "Banco sin CoDi",
    });
    responses[`GET /bank-account/${ids[1]}`] = jsonResponse(404, {
      error: { message: "Bank Account not found", type: "BANK_ACCOUNT_NOT_FOUND" },
    });
    responses[`GET /bank-account/${ids[2]}`] = jsonResponse(503, {
      error: { message: "maintenance", type: "SERVICE_UNAVAILABLE" },
    });
    expect(await t.action(internal.bankAccounts.pollPending, {})).toEqual({ checked: 2, total: 3 });
    expect(await account(t, rows[0])).toMatchObject({ status: "ERROR", errorMessage: "Banco sin CoDi" });
    expect((await account(t, rows[1]))!.errorMessage).toContain("BANK_ACCOUNT_NOT_FOUND");
    expect((await account(t, rows[2]))!.status).toBe("PENDING");
    expect(calls.every((c) => c.includes("https://api.pey.mx/"))).toBe(true);
  });

  test("polled updates: ACTIVE can only fall to ERROR, and ERROR is terminal", async () => {
    const t = setup();
    const user = await signUp(t);
    const id = await register(t, user.token);
    await runDueNow(t);
    const apply = (codiStatus: "PENDING" | "PROCESSING" | "ACTIVE" | "ERROR") =>
      t.mutation(internal.bankAccounts.applyStatus, { bankAccountId: id, codiStatus });
    await apply("PROCESSING");
    await apply("ACTIVE");
    expect(await apply("PENDING")).toBe(false);
    expect((await account(t, id))!.status).toBe("ACTIVE");
    expect(await apply("ERROR")).toBe(true);
    expect(await apply("ACTIVE")).toBe(false);
    expect((await account(t, id))!.status).toBe("ERROR");
  });

  test("the poll rechecks live ACTIVE accounts that leases use and fails stuck registrations", async () => {
    const t = setup();
    testEnv.PEY_MODE = "live";
    testEnv.PEY_API_KEY = "test-key-not-real";
    const peyIds = ["01AAAAAAAAAAAAAAAAAAAAAAB1", "01AAAAAAAAAAAAAAAAAAAAAAB2"];
    const calls: string[] = [];
    let registered = 0;
    vi.stubGlobal("fetch", async (url: string, init?: RequestInit) => {
      calls.push(`${init?.method} ${new URL(url).pathname}`);
      if (init?.method === "POST") return jsonResponse(200, { id: peyIds[registered++], codiStatus: "ACTIVE" });
      return jsonResponse(200, { id: peyIds[0], codiStatus: "ERROR", errorMessage: "Cuenta cancelada" });
    });
    const user = await signUp(t);
    const used = await register(t, user.token);
    await runDueNow(t);
    const unused = await register(t, user.token);
    await runDueNow(t);
    const unitId = await t.mutation(api.units.create, { sessionToken: user.token, label: "Depto" });
    const tenantId = await t.mutation(api.tenants.create, { sessionToken: user.token, name: "Ana", phone: "5512340000" });
    await t.mutation(api.leases.create, {
      sessionToken: user.token,
      unitId,
      tenantId,
      bankAccountId: used,
      rentCentavos: 1,
      dueDay: 20,
      startDate: "2026-11-17",
    });
    const stuck = await register(t, user.token);

    calls.length = 0;
    expect(await t.action(internal.bankAccounts.pollPending, {})).toEqual({ checked: 1, total: 1 });
    expect(calls).toEqual([`GET /bank-account/${peyIds[0]}`]);
    expect((await account(t, used))!.status).toBe("ERROR");
    expect((await account(t, unused))!.status).toBe("ACTIVE");
    expect((await account(t, stuck))!.status).toBe("REGISTERING");

    vi.setSystemTime(NOW + 10 * 60_000 + 1000);
    await t.action(internal.bankAccounts.pollPending, {});
    expect((await account(t, stuck))!.status).toBe("REGISTER_FAILED");
    const listed = await t.query(api.bankAccounts.listMine, { sessionToken: user.token });
    expect(listed.map((a) => a.status)).toEqual(["REGISTER_FAILED", "ACTIVE", "ERROR"]);
    for (const row of listed) expect(row).not.toHaveProperty("errorMessage");
  });
});

describe("review fixes (2026-11-20 flow review, items 11, 23 and 27)", () => {
  test("the same CLABE can't be added twice by one person, unless the earlier copy failed", async () => {
    const t = setup();
    const user = await signUp(t);
    const clabe = nextClabe();
    const first = await register(t, user.token, clabe);
    await expect(register(t, user.token, clabe)).rejects.toThrow("CLABE_REPETIDA");
    await expect(register(t, user.token, ` ${clabe.slice(0, 9)} ${clabe.slice(9)} `)).rejects.toThrow("CLABE_REPETIDA");

    const other = await signUp(t);
    await expect(register(t, other.token, clabe)).resolves.toBeTruthy();

    await t.run((ctx) => ctx.db.patch(first, { status: "REGISTER_FAILED", errorMessage: "INVALID_CLABE: x" }));
    const retry = await register(t, user.token, clabe);
    await t.run((ctx) => ctx.db.patch(retry, { status: "ERROR" }));
    await expect(register(t, user.token, clabe)).resolves.toBeTruthy();
  });

  test("listMine explains failures with a code, never Pey's text, and counts the active leases per account", async () => {
    const t = setup();
    const user = await signUp(t);
    const rejected = await register(t, user.token);
    const timedOut = await register(t, user.token);
    const unavailable = await register(t, user.token);
    const fell = await register(t, user.token);
    const active = await register(t, user.token);
    await t.run(async (ctx) => {
      await ctx.db.patch(rejected, { status: "REGISTER_FAILED", errorMessage: "INVALID_CLABE: clabe is not valid" });
      await ctx.db.patch(timedOut, { status: "REGISTER_FAILED", errorMessage: "REGISTER_TIMEOUT: no response" });
      await ctx.db.patch(unavailable, { status: "REGISTER_FAILED", errorMessage: "HTTP_502: <html>" });
      await ctx.db.patch(fell, { status: "ERROR", errorMessage: "Cuenta cancelada" });
      await ctx.db.patch(active, { status: "ACTIVE" });
    });
    const unitId = await t.mutation(api.units.create, { sessionToken: user.token, label: "Depto" });
    const tenantId = await t.mutation(api.tenants.create, { sessionToken: user.token, name: "Ana", phone: "5512340001" });
    await t.mutation(api.leases.create, {
      sessionToken: user.token,
      unitId,
      tenantId,
      bankAccountId: active,
      rentCentavos: 1,
      dueDay: 20,
      startDate: "2026-11-17",
    });

    const byId = new Map((await t.query(api.bankAccounts.listMine, { sessionToken: user.token })).map((a) => [a._id, a]));
    expect(byId.get(rejected)).toMatchObject({ status: "REGISTER_FAILED", failureCode: "CLABE_RECHAZADA", activeLeaseCount: 0 });
    expect(byId.get(timedOut)).toMatchObject({ status: "REGISTER_FAILED", failureCode: "SIN_RESPUESTA" });
    expect(byId.get(unavailable)).toMatchObject({ failureCode: "SIN_RESPUESTA" });
    expect(byId.get(fell)).toMatchObject({ status: "ERROR", failureCode: "CLABE_RECHAZADA" });
    expect(byId.get(active)).toMatchObject({ status: "ACTIVE", activeLeaseCount: 1 });
    expect(byId.get(active)!.failureCode).toBeUndefined();
    const json = JSON.stringify([...byId.values()]);
    expect(json).not.toMatch(/clabe is not valid|Cuenta cancelada|no response|html/);
  });

  test("a registration call that never answers fails the row instead of leaving it Registrando", async () => {
    const t = setup();
    testEnv.PEY_MODE = "live";
    testEnv.PEY_API_KEY = "test-key-not-real";
    vi.stubGlobal("fetch", async () => {
      throw new Error("socket hang up");
    });
    const user = await signUp(t);
    const id = await register(t, user.token);
    await runDueNow(t);
    expect((await account(t, id))!.status).toBe("REGISTER_FAILED");
    const [row] = await t.query(api.bankAccounts.listMine, { sessionToken: user.token });
    expect(row).toMatchObject({ status: "REGISTER_FAILED", failureCode: "SIN_RESPUESTA" });
  });

  test("the 10-minute sweep fails a registration whose action never reported back", async () => {
    const t = setup();
    const user = await signUp(t);
    const id = await register(t, user.token);
    expect(await t.mutation(internal.bankAccounts.failStuckRegistering, {})).toBe(0);
    vi.setSystemTime(NOW + 10 * 60_000 + 1);
    expect(await t.mutation(internal.bankAccounts.failStuckRegistering, {})).toBe(1);
    expect((await account(t, id))!.status).toBe("REGISTER_FAILED");
  });

  test("an account added in fake mode stops working once the deployment runs live Pey", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5 });
    const tok = { sessionToken: a.landlord.token };
    const charge = (await chargeForLease(t, a.leaseId))!;
    testEnv.PEY_MODE = "live";

    const [row] = await t.query(api.bankAccounts.listMine, tok);
    expect(row).toMatchObject({ status: "ERROR", failureCode: "MODO_PRUEBA", mode: "fake", activeLeaseCount: 1 });
    expect((await t.query(api.leases.list, tok))[0].bankAccountStatus).toBe("ERROR");
    await expect(t.mutation(api.payments.cobrarAhora, { ...tok, chargeId: charge._id, kind: "qr" })).rejects.toThrow(
      "CUENTA_NO_VALIDA",
    );
    const unitId = await t.mutation(api.units.create, { ...tok, label: "Depto 9" });
    await expect(
      t.mutation(api.leases.create, {
        ...tok,
        unitId,
        tenantId: a.tenantId,
        bankAccountId: a.bankAccountId,
        rentCentavos: 1,
        dueDay: 20,
        startDate: "2026-11-17",
      }),
    ).rejects.toThrow("CUENTA_NO_VALIDA");

    // The tenant can't pay into it, so the charge is not marked late past grace.
    vi.setSystemTime(Date.UTC(2026, 10, 20, 6, 1));
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(0);

    // The landlord adds the same CLABE again, now live.
    testEnv.PEY_API_KEY = "test-key-not-real";
    vi.stubGlobal("fetch", async () => jsonResponse(200, { id: "01AAAAAAAAAAAAAAAAAAAAAAC1", codiStatus: "PENDING" }));
    await expect(register(t, a.landlord.token, VALID_CLABE)).resolves.toBeTruthy();
  });
});

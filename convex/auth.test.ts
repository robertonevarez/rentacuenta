import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { SESSION_TTL_MS } from "./lib/auth";
import { CODE_TTL_MS, RESEND_AFTER_MS, SIGNUP_TTL_MS } from "./lib/smsCode";
import { nextPhone, setup, signIn, signUp } from "./test.helpers";
import { testEnv } from "./test.env";

const START = Date.UTC(2026, 10, 17, 18, 0, 0);
const MIN = 60_000;
const DAY = 86_400_000;

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(START);
});
afterEach(() => {
  vi.useRealTimers();
  delete testEnv.SMS_MODE;
  delete testEnv.SMS_STATIC_CODE;
  testEnv.APP_ENV = "dev";
});

const advance = (ms: number) => vi.setSystemTime(Date.now() + ms);

describe("requesting a code", () => {
  test("static mode returns the demo code, says whether the phone is new, and stores only a hash", async () => {
    const t = setup();
    const phone = nextPhone();
    const first = await t.mutation(api.auth.requestCode, { phone });
    expect(first).toEqual({ isNewUser: true, resendAfterMs: RESEND_AFTER_MS, demoCode: "123456" });
    const rows = await t.run(async (ctx) => await ctx.db.query("sms_codes").collect());
    expect(rows).toHaveLength(1);
    expect(rows[0].codeHash).toHaveLength(64);
    expect(rows[0].codeHash).not.toContain("123456");

    const user = await signUp(t);
    advance(RESEND_AFTER_MS);
    expect((await t.mutation(api.auth.requestCode, { phone: user.phone })).isNewUser).toBe(false);
  });

  test("SMS_STATIC_CODE changes the fixed code", async () => {
    testEnv.SMS_STATIC_CODE = "424242";
    const t = setup();
    const phone = nextPhone();
    expect((await t.mutation(api.auth.requestCode, { phone })).demoCode).toBe("424242");
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "123456" })).toMatchObject({
      reason: "CODIGO_INCORRECTO",
    });
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "424242" })).toMatchObject({ ok: true });
  });

  test("live mode refuses until an SMS provider exists", async () => {
    testEnv.SMS_MODE = "live";
    const t = setup();
    await expect(t.mutation(api.auth.requestCode, { phone: nextPhone() })).rejects.toThrow("SMS_NO_DISPONIBLE");
  });

  test("prod never uses the static code, whatever SMS_MODE says", async () => {
    testEnv.APP_ENV = "prod";
    testEnv.SMS_MODE = "static";
    const t = setup();
    await expect(t.mutation(api.auth.requestCode, { phone: nextPhone() })).rejects.toThrow("SMS_NO_DISPONIBLE");
    delete testEnv.SMS_MODE;
    await expect(t.mutation(api.auth.requestCode, { phone: nextPhone() })).rejects.toThrow("SMS_NO_DISPONIBLE");
    expect(await t.run((ctx) => ctx.db.query("sms_codes").collect())).toEqual([]);
  });

  test("rejects bad phones", async () => {
    const t = setup();
    await expect(t.mutation(api.auth.requestCode, { phone: "123" })).rejects.toThrow("TELEFONO_INVALIDO");
  });

  test("a repeat inside 30 s reuses the code; later ones replace it; 5 per hour at most", async () => {
    const t = setup();
    const phone = nextPhone();
    const rows = () => t.run(async (ctx) => await ctx.db.query("sms_codes").collect());
    await t.mutation(api.auth.requestCode, { phone });
    advance(RESEND_AFTER_MS - 1000);
    await t.mutation(api.auth.requestCode, { phone });
    expect(await rows()).toHaveLength(1);

    for (let i = 2; i <= 5; i++) {
      advance(RESEND_AFTER_MS);
      await t.mutation(api.auth.requestCode, { phone });
    }
    const all = await rows();
    expect(all).toHaveLength(5);
    expect(all.filter((r) => r.usedAt === undefined)).toHaveLength(1);
    advance(RESEND_AFTER_MS);
    await expect(t.mutation(api.auth.requestCode, { phone })).rejects.toThrow("DEMASIADOS_CODIGOS");
    advance(60 * MIN);
    await expect(t.mutation(api.auth.requestCode, { phone })).resolves.toBeTruthy();
  });
});

describe("verifying a code", () => {
  test("a new phone gets a sign-up token, then an account with a working session", async () => {
    const t = setup();
    const phone = nextPhone();
    await t.mutation(api.auth.requestCode, { phone });
    const verified = await t.mutation(api.auth.verifyCode, { phone, code: "123456" });
    expect(verified).toMatchObject({ ok: true, status: "needsName" });
    if (!verified.ok || verified.status !== "needsName") throw new Error("expected needsName");
    const done = await t.mutation(api.auth.completeSignUp, { signupToken: verified.signupToken, name: " Ana " });
    expect(done.user).toMatchObject({ phone, name: "Ana" });
    const me = await t.query(api.auth.me, { sessionToken: done.sessionToken });
    expect(me.user.phone).toBe(phone);
    expect(me.isLandlord).toBe(false);
    await expect(
      t.mutation(api.auth.completeSignUp, { signupToken: verified.signupToken, name: "Ana" }),
    ).rejects.toThrow("CODIGO_VENCIDO");
  });

  test("a known phone signs straight in, and the code works once", async () => {
    const t = setup();
    const user = await signUp(t);
    advance(RESEND_AFTER_MS);
    await t.mutation(api.auth.requestCode, { phone: user.phone });
    const result = await t.mutation(api.auth.verifyCode, { phone: user.phone, code: "123456" });
    expect(result).toMatchObject({ ok: true, status: "signedIn", user: { _id: user.userId } });
    expect(await t.mutation(api.auth.verifyCode, { phone: user.phone, code: "123456" })).toEqual({
      ok: false,
      reason: "CODIGO_VENCIDO",
    });
  });

  test("five wrong codes burn the code; a fresh request works again", async () => {
    const t = setup();
    const phone = nextPhone();
    await t.mutation(api.auth.requestCode, { phone });
    for (let left = 4; left >= 1; left--) {
      expect(await t.mutation(api.auth.verifyCode, { phone, code: "000000" })).toEqual({
        ok: false,
        reason: "CODIGO_INCORRECTO",
        attemptsLeft: left,
      });
    }
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "000000" })).toEqual({
      ok: false,
      reason: "CODIGO_VENCIDO",
    });
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "123456" })).toMatchObject({
      reason: "CODIGO_VENCIDO",
    });
    // The burned code is no longer reusable inside the 30 s window either.
    await t.mutation(api.auth.requestCode, { phone });
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "123456" })).toMatchObject({ ok: true });
  });

  test("codes expire after 10 minutes; malformed codes count as wrong", async () => {
    const t = setup();
    const phone = nextPhone();
    await t.mutation(api.auth.requestCode, { phone });
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "12a456" })).toMatchObject({
      reason: "CODIGO_INCORRECTO",
      attemptsLeft: 4,
    });
    advance(CODE_TTL_MS);
    expect(await t.mutation(api.auth.verifyCode, { phone, code: "123456" })).toEqual({
      ok: false,
      reason: "CODIGO_VENCIDO",
    });
    expect(await t.mutation(api.auth.verifyCode, { phone: nextPhone(), code: "123456" })).toEqual({
      ok: false,
      reason: "CODIGO_VENCIDO",
    });
  });
});

describe("completing sign-up", () => {
  test("rejects bad names, unknown or stale tokens", async () => {
    const t = setup();
    const phone = nextPhone();
    await t.mutation(api.auth.requestCode, { phone });
    const verified = await t.mutation(api.auth.verifyCode, { phone, code: "123456" });
    if (!verified.ok || verified.status !== "needsName") throw new Error("expected needsName");
    await expect(
      t.mutation(api.auth.completeSignUp, { signupToken: verified.signupToken, name: "  " }),
    ).rejects.toThrow("DATOS_INVALIDOS");
    await expect(t.mutation(api.auth.completeSignUp, { signupToken: "nope", name: "Ana" })).rejects.toThrow(
      "CODIGO_VENCIDO",
    );
    await expect(t.mutation(api.auth.completeSignUp, { signupToken: "", name: "Ana" })).rejects.toThrow(
      "CODIGO_VENCIDO",
    );
    advance(SIGNUP_TTL_MS);
    await expect(
      t.mutation(api.auth.completeSignUp, { signupToken: verified.signupToken, name: "Ana" }),
    ).rejects.toThrow("CODIGO_VENCIDO");
  });

  test("a phone that got an account meanwhile can't be signed up twice", async () => {
    const t = setup();
    const phone = nextPhone();
    await t.mutation(api.auth.requestCode, { phone });
    const first = await t.mutation(api.auth.verifyCode, { phone, code: "123456" });
    if (!first.ok || first.status !== "needsName") throw new Error("expected needsName");
    advance(RESEND_AFTER_MS);
    await signUp(t, { phone });
    await expect(
      t.mutation(api.auth.completeSignUp, { signupToken: first.signupToken, name: "Ana" }),
    ).rejects.toThrow("TELEFONO_REGISTRADO");
  });

  test("links existing tenant rows with the same phone", async () => {
    const t = setup();
    const landlord = await signUp(t);
    const phone = nextPhone();
    await t.mutation(api.tenants.create, { sessionToken: landlord.token, name: "Ana", phone });
    const tenant = await signUp(t, { phone });
    const me = await t.query(api.auth.me, { sessionToken: tenant.token });
    expect(me.isTenant).toBe(true);
  });
});

describe("sessions", () => {
  test("sessions expire after 180 days", async () => {
    const t = setup();
    const user = await signUp(t);
    vi.setSystemTime(START + SESSION_TTL_MS - MIN);
    await expect(t.query(api.auth.me, { sessionToken: user.token })).resolves.toBeTruthy();
    vi.setSystemTime(START + SESSION_TTL_MS + 1);
    await expect(t.query(api.auth.me, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
  });

  test("logout invalidates the token; garbage tokens are rejected; sign-in again works", async () => {
    const t = setup();
    const user = await signUp(t);
    await t.mutation(api.auth.logOut, { sessionToken: user.token });
    await expect(t.query(api.auth.me, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.auth.me, { sessionToken: "nope" })).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.auth.me, { sessionToken: "" })).rejects.toThrow("NO_AUTORIZADO");
    advance(RESEND_AFTER_MS);
    const again = await signIn(t, user.phone);
    expect((await t.query(api.auth.me, { sessionToken: again })).user._id).toBe(user.userId);
  });

});

describe("sliding sessions and the server date", () => {
  test("a session used again gets a fresh 180 days, written at most once a day", async () => {
    const t = setup();
    const user = await signUp(t);
    const session = () => t.run(async (ctx) => (await ctx.db.query("sessions").collect())[0]);
    const first = await t.mutation(api.auth.renewSession, { sessionToken: user.token });
    expect(first.expiresAt).toBe((await session()).expiresAt);
    expect(first.expiresAt - (START + SESSION_TTL_MS)).toBeLessThan(MIN);

    vi.setSystemTime(START + 100 * DAY);
    const renewed = await t.mutation(api.auth.renewSession, { sessionToken: user.token });
    expect(renewed.expiresAt).toBe(START + 100 * DAY + SESSION_TTL_MS);
    const before = await session();
    vi.setSystemTime(START + 100 * DAY + 12 * 60 * MIN);
    expect(await t.mutation(api.auth.renewSession, { sessionToken: user.token })).toEqual(renewed);
    expect((await session()).lastUsedAt).toBe(before.lastUsedAt);

    // Any write renews too; the session outlives 180 days from sign-in.
    vi.setSystemTime(START + 150 * DAY);
    await t.mutation(api.units.create, { sessionToken: user.token, label: "Depto" });
    vi.setSystemTime(START + 300 * DAY);
    await expect(t.query(api.auth.me, { sessionToken: user.token })).resolves.toBeTruthy();
    vi.setSystemTime(START + 150 * DAY + SESSION_TTL_MS + 1);
    await expect(t.query(api.auth.me, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.mutation(api.auth.renewSession, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
  });

  test("auth.me returns the stored date, not the clock", async () => {
    const t = setup();
    const user = await signUp(t);
    expect((await t.query(api.auth.me, { sessionToken: user.token })).today).toBe("2026-11-17");
    await t.mutation(internal.appState.setToday, { date: "2026-12-11" });
    expect((await t.query(api.auth.me, { sessionToken: user.token })).today).toBe("2026-12-11");
  });
});

describe("demo accounts", () => {
  test("static mode lists the seeded cast, landlord first, and never a real sign-up", async () => {
    const t = setup();
    expect(await t.query(api.auth.demoAccounts, {})).toEqual([]);
    const outsider = await signUp(t, { name: "Persona Real" });
    await t.mutation(internal.demo.seed, { demoDate: "2026-11-17" });
    const accounts = await t.query(api.auth.demoAccounts, {});
    expect(accounts).toEqual([
      { name: "Carlos Ramírez", phone: "5511110001", role: "arrendador", detail: "Arrendador · 5 rentas" },
      { name: "Ana López", phone: "5522220002", role: "inquilino", detail: "Inquilina · Depto 3" },
      { name: "Luis Hernández", phone: "5533330003", role: "inquilino", detail: "Inquilino · Depto 1" },
      { name: "María Fernández", phone: "5533330004", role: "inquilino", detail: "Inquilina · Depto 2" },
      { name: "Jorge Ruiz", phone: "5533330005", role: "inquilino", detail: "Inquilino · Casa Coyoacán" },
      { name: "Sofía Torres", phone: "5533330006", role: "inquilino", detail: "Inquilina · Local 2" },
    ]);
    expect(accounts.map((a) => a.phone)).not.toContain(outsider.phone);
  });

  test("a seeded account with nothing active says so; Ana's real celular is listed", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: "2026-11-17", anaPhone: "5544443333" });
    await t.run(async (ctx) => {
      for (const lease of await ctx.db.query("leases").collect()) await ctx.db.patch(lease._id, { status: "ended" });
    });
    const accounts = await t.query(api.auth.demoAccounts, {});
    expect(accounts).toHaveLength(6);
    expect(accounts.every((a) => a.role === "sin_rentas" && a.detail === "Sin rentas")).toBe(true);
    expect(accounts.find((a) => a.name === "Ana López")?.phone).toBe("5544443333");
  });

  test("live SMS and prod list nothing, even with the demo seeded", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: "2026-11-17" });
    testEnv.SMS_MODE = "live";
    expect(await t.query(api.auth.demoAccounts, {})).toEqual([]);
    delete testEnv.SMS_MODE;
    testEnv.APP_ENV = "prod";
    expect(await t.query(api.auth.demoAccounts, {})).toEqual([]);
  });
});

import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { SESSION_TTL_MS } from "./lib/auth";
import { fromBase64 } from "./lib/crypto";
import { PIN_ITERATIONS } from "./lib/pin";
import { nextPhone, setup, signUp } from "./test.helpers";

const START = Date.UTC(2026, 10, 17, 18, 0, 0);
const MIN = 60_000;

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(START);
});
afterEach(() => {
  vi.useRealTimers();
});

describe("sign-up and PIN hashing", () => {
  test("sign-up returns a working session and stores only a salted PBKDF2 hash", async () => {
    const t = setup();
    const a = await signUp(t, { pin: "246810" });
    const b = await signUp(t, { pin: "246810" });
    const me = await t.query(api.auth.me, { sessionToken: a.token });
    expect(me.user.phone).toBe(a.phone);
    expect(me.isLandlord).toBe(false);
    expect(me.isTenant).toBe(false);

    const [ua, ub, sessions] = await t.run(async (ctx) => [
      await ctx.db.get(a.userId),
      await ctx.db.get(b.userId),
      await ctx.db.query("sessions").collect(),
    ] as const);
    expect(ua!.pinHash).not.toContain("246810");
    expect(fromBase64(ua!.pinSalt).length).toBe(16);
    expect(fromBase64(ua!.pinHash).length).toBe(32);
    expect(ua!.pinIterations).toBe(PIN_ITERATIONS);
    expect(ua!.pinHash).not.toBe(ub!.pinHash);
    expect(sessions.every((s) => s.tokenHash !== a.token && s.tokenHash.length === 64)).toBe(true);
  });

  test("rejects bad input and duplicate phones", async () => {
    const t = setup();
    const phone = nextPhone();
    await signUp(t, { phone });
    await expect(signUp(t, { phone })).rejects.toThrow("TELEFONO_REGISTRADO");
    await expect(signUp(t, { phone: "123" })).rejects.toThrow("TELEFONO_INVALIDO");
    await expect(signUp(t, { pin: "12345" })).rejects.toThrow("PIN_INVALIDO");
    await expect(signUp(t, { pin: "abcdef" })).rejects.toThrow("PIN_INVALIDO");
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

describe("login", () => {
  test("correct PIN logs in, wrong PIN returns a result instead of throwing", async () => {
    const t = setup();
    const user = await signUp(t, { pin: "111222" });
    const ok = await t.mutation(api.auth.logIn, { phone: user.phone, pin: "111222" });
    expect(ok.ok).toBe(true);
    if (ok.ok) {
      const me = await t.query(api.auth.me, { sessionToken: ok.sessionToken });
      expect(me.user._id).toBe(user.userId);
    }
    const bad = await t.mutation(api.auth.logIn, { phone: user.phone, pin: "000000" });
    expect(bad).toEqual({ ok: false, reason: "PIN_INCORRECTO", attemptsLeft: 4 });
    const missing = await t.mutation(api.auth.logIn, { phone: nextPhone(), pin: "111222" });
    expect(missing).toEqual({ ok: false, reason: "NO_EXISTE" });
    const failures = await t.run(async (ctx) => (await ctx.db.get(user.userId))!.failedPinCount);
    expect(failures).toBe(1);
  });

  test("lockout escalates 15 min, 1 h, 24 h and success resets it", async () => {
    const t = setup();
    const user = await signUp(t, { pin: "111222" });
    const wrong = () => t.mutation(api.auth.logIn, { phone: user.phone, pin: "999999" });
    const right = () => t.mutation(api.auth.logIn, { phone: user.phone, pin: "111222" });

    const expectLockAfterFive = async (durationMs: number) => {
      for (let i = 1; i <= 4; i++) {
        expect(await wrong()).toEqual({ ok: false, reason: "PIN_INCORRECTO", attemptsLeft: 5 - i });
      }
      const before = Date.now();
      const locked = await wrong();
      expect(locked).toMatchObject({ ok: false, reason: "BLOQUEADO" });
      const lockedUntil = (locked as { lockedUntil: number }).lockedUntil;
      // convex-test can nudge the clock by a millisecond inside a transaction.
      expect(Math.abs(lockedUntil - before - durationMs)).toBeLessThan(10);
      expect((await right()).ok).toBe(false);
      vi.setSystemTime(Date.now() + durationMs - 1000);
      expect(await right()).toMatchObject({ ok: false, reason: "BLOQUEADO" });
      vi.setSystemTime(Date.now() + 1001);
    };

    await expectLockAfterFive(15 * MIN);
    let row = await t.run(async (ctx) => (await ctx.db.get(user.userId))!);
    expect(row.lockLevel).toBe(1);
    expect(row.failedPinCount).toBe(0);
    await expectLockAfterFive(60 * MIN);
    await expectLockAfterFive(24 * 60 * MIN);
    await expectLockAfterFive(24 * 60 * MIN);

    expect((await right()).ok).toBe(true);
    row = await t.run(async (ctx) => (await ctx.db.get(user.userId))!);
    expect(row.lockLevel).toBe(0);
    expect(row.failedPinCount).toBe(0);
    expect(row.lockedUntil).toBeUndefined();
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

  test("logout invalidates the token; garbage tokens are rejected", async () => {
    const t = setup();
    const user = await signUp(t);
    await t.mutation(api.auth.logOut, { sessionToken: user.token });
    await expect(t.query(api.auth.me, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.auth.me, { sessionToken: "nope" })).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.auth.me, { sessionToken: "" })).rejects.toThrow("NO_AUTORIZADO");
  });

  test("mode switching and PIN change", async () => {
    const t = setup();
    const user = await signUp(t, { pin: "123456" });
    await t.mutation(api.auth.setMode, { sessionToken: user.token, mode: "tenant" });
    expect((await t.query(api.auth.me, { sessionToken: user.token })).user.lastMode).toBe("tenant");
    expect(
      await t.mutation(api.auth.changePin, { sessionToken: user.token, currentPin: "000000", newPin: "654321" }),
    ).toMatchObject({ ok: false, reason: "PIN_INCORRECTO" });
    expect(
      await t.mutation(api.auth.changePin, { sessionToken: user.token, currentPin: "123456", newPin: "654321" }),
    ).toEqual({ ok: true });
    expect((await t.mutation(api.auth.logIn, { phone: user.phone, pin: "654321" })).ok).toBe(true);
  });

  test("admin PIN reset clears the lock and signs out every device", async () => {
    const t = setup();
    const user = await signUp(t, { pin: "123456" });
    for (let i = 0; i < 5; i++) await t.mutation(api.auth.logIn, { phone: user.phone, pin: "000000" });
    await t.mutation(internal.auth.adminResetPin, { phone: user.phone, newPin: "777888" });
    await expect(t.query(api.auth.me, { sessionToken: user.token })).rejects.toThrow("NO_AUTORIZADO");
    expect((await t.mutation(api.auth.logIn, { phone: user.phone, pin: "777888" })).ok).toBe(true);
  });
});

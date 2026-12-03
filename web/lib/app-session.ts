/**
 * The signed-in web app's session: which backend it talks to and the session token. The production
 * backend is same-origin ("/api"); the demo is the dev backend (fake Pey, seeded accounts), like the
 * iOS app's "Explorar como demo". Each mode keeps its own session, so entering the demo never touches
 * a real sign-in. Everything here is best effort: storage can be blocked (private windows).
 */
import { apiBase } from "./rpc";

export type Mode = "prod" | "demo";

/** The dev API stage, the same one iOS' DEMO_API_URL points at (CORS is open on /rpc). */
export const DEMO_API_URL = (process.env.NEXT_PUBLIC_DEMO_API_URL?.trim() || "https://fepwfjo3vf.execute-api.us-east-2.amazonaws.com/dev").replace(/\/+$/, "");

export function baseFor(mode: Mode): string {
  return mode === "demo" ? DEMO_API_URL : apiBase();
}

const MODE_KEY = "rc.mode";
const tokenKey = (mode: Mode) => `rc.session.${mode}`;

function read(key: string): string | null {
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}
function write(key: string, value: string | null) {
  try {
    if (value === null) window.localStorage.removeItem(key);
    else window.localStorage.setItem(key, value);
  } catch {
    // Storage is blocked: the session lasts until the tab closes.
  }
}

export function loadMode(): Mode {
  return read(MODE_KEY) === "demo" ? "demo" : "prod";
}
export function saveMode(mode: Mode) {
  write(MODE_KEY, mode);
}
export function loadToken(mode: Mode): string | null {
  return read(tokenKey(mode));
}
export function saveToken(mode: Mode, token: string | null) {
  write(tokenKey(mode), token);
}

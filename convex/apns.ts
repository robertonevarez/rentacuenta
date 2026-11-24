/// <reference types="node" />
"use node";

import { constants, connect, type ClientHttp2Session } from "node:http2";
import { createPrivateKey, sign, type KeyObject } from "node:crypto";
import { v } from "convex/values";
import { internalAction } from "./_generated/server";
import { apnsConfig, apnsHost, type ApnsConfig, type ApnsResult } from "./lib/apns";

const REQUEST_TIMEOUT_MS = 10_000;
/** Apple accepts a provider token for an hour and refuses refreshes more often than every 20 minutes. */
const TOKEN_REUSE_SECONDS = 50 * 60;

let cachedKey: { pem: string; key: KeyObject } | null = null;
let cachedJwt: { keyId: string; teamId: string; issuedAt: number; jwt: string } | null = null;

/** Accepts the .p8 PEM as pasted (real newlines) or with literal "\n" from a one-line setting. */
function privateKeyFor(pem: string): KeyObject {
  const normalized = pem.replace(/\\n/g, "\n").trim();
  if (cachedKey?.pem !== normalized) cachedKey = { pem: normalized, key: createPrivateKey(normalized) };
  return cachedKey.key;
}

function base64url(value: string): string {
  return Buffer.from(value).toString("base64url");
}

/** ES256 provider token (header kid, claims iss and iat), reused for up to 50 minutes. */
function providerToken(config: ApnsConfig): string {
  const now = Math.floor(Date.now() / 1000);
  if (
    cachedJwt &&
    cachedJwt.keyId === config.keyId &&
    cachedJwt.teamId === config.teamId &&
    now - cachedJwt.issuedAt < TOKEN_REUSE_SECONDS
  ) {
    return cachedJwt.jwt;
  }
  const input = `${base64url(JSON.stringify({ alg: "ES256", kid: config.keyId }))}.${base64url(
    JSON.stringify({ iss: config.teamId, iat: now }),
  )}`;
  const signature = sign("sha256", Buffer.from(input), {
    key: privateKeyFor(config.privateKey),
    dsaEncoding: "ieee-p1363",
  });
  const jwt = `${input}.${signature.toString("base64url")}`;
  cachedJwt = { keyId: config.keyId, teamId: config.teamId, issuedAt: now, jwt };
  return jwt;
}

function sendOne(
  session: ClientHttp2Session,
  config: ApnsConfig,
  jwt: string,
  token: string,
  payload: string,
): Promise<ApnsResult> {
  return new Promise((resolve) => {
    let settled = false;
    const done = (result: ApnsResult) => {
      if (!settled) {
        settled = true;
        resolve(result);
      }
    };
    const request = session.request({
      [constants.HTTP2_HEADER_METHOD]: "POST",
      [constants.HTTP2_HEADER_PATH]: `/3/device/${token}`,
      authorization: `bearer ${jwt}`,
      "apns-topic": config.bundleId,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "content-type": "application/json",
    });
    let status = 0;
    let body = "";
    request.setEncoding("utf8");
    request.on("response", (headers) => {
      status = Number(headers[constants.HTTP2_HEADER_STATUS]) || 0;
    });
    request.on("data", (chunk: string) => {
      body += chunk;
    });
    request.on("end", () => {
      let reason: string | undefined;
      if (body) {
        try {
          reason = (JSON.parse(body) as { reason?: string }).reason;
        } catch {
          reason = body.slice(0, 100);
        }
      }
      done({ token, status, reason });
    });
    request.on("error", (error) => done({ token, status: 0, reason: error.message }));
    request.setTimeout(REQUEST_TIMEOUT_MS, () => {
      request.close(constants.NGHTTP2_CANCEL);
      done({ token, status: 0, reason: "Timeout" });
    });
    request.end(payload);
  });
}

/** Sends one payload to each token over a single HTTP/2 connection (APNs refuses HTTP/1.1). */
export const send = internalAction({
  args: { tokens: v.array(v.string()), payload: v.string() },
  handler: async (_ctx, { tokens, payload }): Promise<ApnsResult[]> => {
    const config = apnsConfig();
    if (!config) throw new Error("APNs is not configured");
    const jwt = providerToken(config);
    const session = connect(`https://${apnsHost(config.environment)}`);
    try {
      await new Promise<void>((resolve, reject) => {
        session.once("connect", () => resolve());
        // Stays attached after connecting, so a late connection error can't crash the action.
        session.on("error", reject);
      });
      return await Promise.all(tokens.map((token) => sendOne(session, config, jwt, token, payload)));
    } finally {
      session.close();
    }
  },
});

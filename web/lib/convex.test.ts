import { describe, expect, it } from "vitest";
import { DEV_CONVEX_URL, resolveConvexUrl } from "./convex";

describe("resolveConvexUrl", () => {
  it("uses NEXT_PUBLIC_CONVEX_URL without a trailing slash", () => {
    expect(resolveConvexUrl({ NEXT_PUBLIC_CONVEX_URL: "https://example-123.convex.cloud/" })).toBe(
      "https://example-123.convex.cloud",
    );
  });

  it("falls back to the dev deployment outside production", () => {
    expect(resolveConvexUrl({})).toBe(DEV_CONVEX_URL);
    expect(resolveConvexUrl({ VERCEL_ENV: "preview" })).toBe(DEV_CONVEX_URL);
  });

  it("fails closed in production when the URL is missing", () => {
    expect(() => resolveConvexUrl({ VERCEL_ENV: "production" })).toThrow(/NEXT_PUBLIC_CONVEX_URL/);
  });

  it("rejects plain http for remote hosts", () => {
    expect(() => resolveConvexUrl({ NEXT_PUBLIC_CONVEX_URL: "http://example.convex.cloud" })).toThrow(/https/);
    expect(resolveConvexUrl({ NEXT_PUBLIC_CONVEX_URL: "http://127.0.0.1:3210" })).toBe("http://127.0.0.1:3210");
  });
});

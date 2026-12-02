import { describe, expect, it } from "vitest";
import { TOKEN_ROUTE_PATTERNS, baseHeaders, privateHeaders } from "./security-headers";

describe("security headers", () => {
  it("marks token routes as private and leaves the landing page indexable", () => {
    expect(TOKEN_ROUTE_PATTERNS).toEqual(["/t/*", "/r/*", "/i/*"]);
    expect(privateHeaders).toContainEqual({ key: "Referrer-Policy", value: "no-referrer" });
    expect(privateHeaders).toContainEqual({ key: "X-Robots-Tag", value: "noindex, nofollow" });
    expect(privateHeaders).toContainEqual({ key: "Cache-Control", value: "private, no-store" });
    expect(baseHeaders.some((h) => h.key === "X-Robots-Tag")).toBe(false);
    expect(baseHeaders).toContainEqual({ key: "X-Content-Type-Options", value: "nosniff" });
    expect(baseHeaders).toContainEqual({ key: "X-Frame-Options", value: "DENY" });
  });
});

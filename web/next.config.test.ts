import { describe, expect, it } from "vitest";
import nextConfig from "./next.config";

describe("next.config headers", () => {
  it("marks token routes as private and leaves the landing page indexable", async () => {
    const rules = await nextConfig.headers!();
    const bySource = new Map(rules.map((rule) => [rule.source, rule.headers]));

    for (const source of ["/t/:token*", "/r/:token*", "/i/:token*"]) {
      const headers = bySource.get(source);
      expect(headers).toContainEqual({ key: "Referrer-Policy", value: "no-referrer" });
      expect(headers).toContainEqual({ key: "X-Robots-Tag", value: "noindex, nofollow" });
    }

    const global = bySource.get("/:path*") ?? [];
    expect(global.some((h) => h.key === "X-Robots-Tag")).toBe(false);
    expect(global).toContainEqual({ key: "X-Content-Type-Options", value: "nosniff" });
  });
});

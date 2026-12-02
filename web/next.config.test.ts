import { describe, expect, it } from "vitest";
import nextConfig from "./next.config";

describe("next.config", () => {
  it("builds a static export for S3 + CloudFront", () => {
    expect(nextConfig.output).toBe("export");
    expect(nextConfig.trailingSlash).toBe(true);
    expect(nextConfig.images?.unoptimized).toBe(true);
    // Headers can't be set by a static export; they live in the CloudFront policies.
    expect(nextConfig.headers).toBeUndefined();
  });
});

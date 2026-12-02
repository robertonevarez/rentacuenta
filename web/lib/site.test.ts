import { describe, expect, it } from "vitest";
import { resolveSiteUrl } from "./site";

describe("resolveSiteUrl", () => {
  it("prefers NEXT_PUBLIC_SITE_URL", () => {
    expect(resolveSiteUrl({ NEXT_PUBLIC_SITE_URL: "https://example.com", NODE_ENV: "production" }).href).toBe(
      "https://example.com/",
    );
  });

  it("uses the production domain in a production build", () => {
    expect(resolveSiteUrl({ NODE_ENV: "production" }).origin).toBe("https://rentacuenta.com");
  });

  it("defaults to the local dev server on port 3100", () => {
    expect(resolveSiteUrl({}).origin).toBe("http://localhost:3100");
  });
});

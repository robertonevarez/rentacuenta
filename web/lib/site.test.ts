import { describe, expect, it } from "vitest";
import { resolveSiteUrl } from "./site";

describe("resolveSiteUrl", () => {
  it("prefers NEXT_PUBLIC_SITE_URL", () => {
    expect(resolveSiteUrl({ NEXT_PUBLIC_SITE_URL: "https://rentacuenta.com", VERCEL_URL: "x.vercel.app" }).href).toBe(
      "https://rentacuenta.com/",
    );
  });

  it("uses the production domain on production and the deployment URL elsewhere", () => {
    expect(
      resolveSiteUrl({
        VERCEL_ENV: "production",
        VERCEL_PROJECT_PRODUCTION_URL: "rentacuenta.vercel.app",
        VERCEL_URL: "abc.vercel.app",
      }).origin,
    ).toBe("https://rentacuenta.vercel.app");
    expect(resolveSiteUrl({ VERCEL_ENV: "preview", VERCEL_URL: "abc.vercel.app" }).origin).toBe("https://abc.vercel.app");
  });

  it("defaults to the local dev server on port 3100", () => {
    expect(resolveSiteUrl({}).origin).toBe("http://localhost:3100");
  });
});

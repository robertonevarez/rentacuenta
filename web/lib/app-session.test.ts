import { describe, expect, it } from "vitest";
import { DEMO_API_URL, baseFor } from "./app-session";

describe("app session", () => {
  it("uses the same-origin API in production and the dev stage in the demo", () => {
    expect(baseFor("prod")).toBe("/api");
    expect(baseFor("demo")).toBe(DEMO_API_URL);
    expect(DEMO_API_URL).toMatch(/^https:\/\/.+\/dev$/);
  });
});

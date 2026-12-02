import { describe, expect, it } from "vitest";
import { tokenFromPath } from "./use-url-token";

describe("tokenFromPath", () => {
  it("reads the token after the route prefix", () => {
    expect(tokenFromPath("/t/abcDEF123_-abcDEF123_-", "t")).toBe("abcDEF123_-abcDEF123_-");
    expect(tokenFromPath("/r/abc/", "r")).toBe("abc");
    expect(tokenFromPath("/i/abc", "i")).toBe("abc");
  });

  it("is null for other routes", () => {
    expect(tokenFromPath("/t/", "t")).toBeNull();
    expect(tokenFromPath("/r/abc", "t")).toBeNull();
    expect(tokenFromPath("/", "i")).toBeNull();
  });
});

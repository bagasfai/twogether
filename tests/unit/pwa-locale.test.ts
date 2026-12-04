import { describe, expect, it } from "vitest";
import { resolveBannerLocale } from "@/lib/pwa/locale";

describe("resolveBannerLocale", () => {
  it.each([
    ["en", "en"],
    ["id", "id"],
    [undefined, "id"],
    ["", "id"],
    ["EN", "id"],
    ["fr", "id"],
  ])("%j resolves to %s", (cookie, expected) => {
    expect(resolveBannerLocale(cookie)).toBe(expected);
  });
});

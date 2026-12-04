import { describe, expect, it } from "vitest";
import { config } from "@/proxy";

describe("proxy matcher", () => {
  const pattern = new RegExp("^" + config.matcher[0] + "$");

  it.each([
    "/manifest.webmanifest",
    "/icons/icon-192.png",
    "/icons/icon-512.png",
    "/icons/icon-maskable-512.png",
  ])("skips %s", (pathname) => {
    expect(pattern.test(pathname)).toBe(false);
  });

  it.each(["/dashboard", "/", "/en/about"])("matches %s", (pathname) => {
    expect(pattern.test(pathname)).toBe(true);
  });
});

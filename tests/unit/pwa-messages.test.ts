import { describe, expect, it } from "vitest";
import en from "@/messages/en.json";
import id from "@/messages/id.json";

const KEYS = ["installTitle", "installBody", "installAction", "iosBody", "dismiss"];

describe.each([
  ["en", en],
  ["id", id],
])("%s pwa messages", (_locale, messages) => {
  const pwa = (messages as Record<string, unknown>).pwa as Record<string, unknown> | undefined;

  it("has exactly the banner keys", () => {
    expect(Object.keys(pwa ?? {}).sort()).toEqual([...KEYS].sort());
  });

  it("has a non-empty string for every key", () => {
    for (const key of KEYS) {
      expect(typeof pwa?.[key]).toBe("string");
      expect((pwa?.[key] as string).length).toBeGreaterThan(0);
    }
  });
});

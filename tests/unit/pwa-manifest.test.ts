import { existsSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import manifest from "@/app/manifest";
import { BACKGROUND_COLOR, THEME_COLOR } from "@/lib/pwa/theme";

describe("web app manifest", () => {
  const m = manifest();

  it("identifies the app and launches into the dashboard", () => {
    expect(m.id).toBe("/");
    expect(m.start_url).toBe("/dashboard");
    expect(m.scope).toBe("/");
    expect(m.display).toBe("standalone");
    expect(m.lang).toBe("en");
    expect(m.name).toBe("Jakbar Twogether");
    expect(m.short_name).toBe("Twogether");
  });

  it("uses the shared theme colors", () => {
    expect(m.theme_color).toBe(THEME_COLOR);
    expect(m.background_color).toBe(BACKGROUND_COLOR);
  });

  it("declares exactly the three icons with separate purposes", () => {
    expect(m.icons).toEqual([
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      {
        src: "/icons/icon-maskable-512.png",
        sizes: "512x512",
        type: "image/png",
        purpose: "maskable",
      },
    ]);
  });

  it("points every icon at a file under public", () => {
    for (const icon of m.icons ?? []) {
      expect(existsSync(path.join(process.cwd(), "public", icon.src))).toBe(true);
    }
  });

  it("has a non-empty description", () => {
    expect(typeof m.description).toBe("string");
    expect(m.description?.length).toBeGreaterThan(0);
  });
});

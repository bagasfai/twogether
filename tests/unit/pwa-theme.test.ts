import { describe, expect, it, vi } from "vitest";

vi.mock("next/font/google", () => {
  const font = () => ({ variable: "", className: "" });
  return { Figtree: font, Barlow_Condensed: font, Geist_Mono: font };
});

import { BACKGROUND_COLOR, THEME_COLOR } from "@/lib/pwa/theme";
import { metadata, viewport } from "@/app/layout";

describe("pwa theme", () => {
  it("exposes the navy theme color", () => {
    expect(THEME_COLOR).toBe("#051f67");
  });

  it("exposes the page background color", () => {
    expect(BACKGROUND_COLOR).toBe("#f5fbff");
  });

  it("uses the shared theme color in the root viewport", () => {
    expect(viewport.themeColor).toBe(THEME_COLOR);
  });

  it("marks the app as apple web app capable", () => {
    expect(metadata.appleWebApp).toEqual({
      capable: true,
      title: "Twogether",
      statusBarStyle: "default",
    });
  });
});

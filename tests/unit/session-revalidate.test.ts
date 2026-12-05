import { describe, expect, it } from "vitest";
import { publicSessionRevalidationPaths } from "@/lib/sessions/revalidate";

describe("publicSessionRevalidationPaths", () => {
  it("revalidates the home page, the public session list and every detail page across every locale", () => {
    expect(publicSessionRevalidationPaths()).toEqual([
      { path: "/[locale]/(marketing)", type: "page" },
      { path: "/[locale]/(marketing)/sessions", type: "page" },
      { path: "/[locale]/(marketing)/sessions/[id]", type: "page" },
    ]);
  });
});

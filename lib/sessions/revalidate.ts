import type { RevalidationPath } from "@/lib/gallery/revalidate";

// The home page (upcoming session cards), the public session list and the
// detail pages. The [locale] pattern invalidates every locale in one call,
// where a literal "/sessions" reached only the default-locale list; the
// dynamic [id] page needs type "page".
export function publicSessionRevalidationPaths(): RevalidationPath[] {
  return [
    { path: "/[locale]/(marketing)", type: "page" },
    { path: "/[locale]/(marketing)/sessions", type: "page" },
    { path: "/[locale]/(marketing)/sessions/[id]", type: "page" },
  ];
}

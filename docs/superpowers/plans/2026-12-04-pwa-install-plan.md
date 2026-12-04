# Installable App (PWA) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Members and hosts can install Jakbar Twogether to the home screen and open it standalone at `/dashboard`, with a dismissible install hint inside `(app)`.

**Architecture:** A static `app/manifest.ts` plus three committed PNG icons and a shared theme-color module feed the manifest and the root `viewport`. A pure helper module (`lib/pwa/`) holds all install-banner decisions so they are unit-testable in the node-only Vitest environment; a thin client component and a server slot (cookie locale + `pwa` messages) wire it into `app/(app)/layout.tsx`. No service worker.

**Tech Stack:** Next.js App Router (breaking-change version: read `node_modules/next/dist/docs/` before each Next API), next-intl, shadcn `Button`, lucide-react, Vitest (environment `node`), `sharp` (transitive, script only).

**Spec:** `docs/superpowers/specs/2026-12-04-pwa-install-design.md`

## Global Constraints

- No service worker, offline cache, push, or background sync.
- One static manifest: `name: "Jakbar Twogether"`, `short_name: "Twogether"`, `id: "/"`, `start_url: "/dashboard"`, `scope: "/"`, `display: "standalone"`, `lang: "en"`.
- Icons: `/icons/icon-192.png` (192, `any`), `/icons/icon-512.png` (512, `any`), `/icons/icon-maskable-512.png` (512, `maskable`, separate entry).
- Colors as hex: `theme_color` `#051f67` (navy, `oklch(28% 0.13 264)`), `background_color` `#f5fbff` (`oklch(98.5% 0.008 240)`). One shared constants module, imported by manifest and `viewport`.
- Both locales (`en`, `id`) get every new user-visible string. Default locale is `id`.
- No new dependencies. Do not add `sharp` to `package.json`; the script uses the copy already in `node_modules`.
- No explanatory comments in code.
- Do not run the app; the dev server is on port 3000. Verification is Vitest, `npm run lint`, `npx next typegen && npx tsc --noEmit`. The user runs Lighthouse.
- Read the matching Next.js guide in `node_modules/next/dist/docs/` before using a Next API (`manifest`, `viewport`, `cookies`).
- `proxy.ts` and `tests/unit/proxy-is-protected.test.ts` already carry unrelated uncommitted changes. Stage only PWA hunks there (`git add -p`), or run in a clean worktree.

## Review Focus

1. Stored dismissal that is corrupt (`"abc"`, `""`) or a timestamp in the future (clock moved back) must count as not dismissed, never hide the banner forever. Pinned in Task 5.
2. `localStorage` that throws (private mode, blocked storage) or is `null` must not crash the banner or the layout. Pinned in Task 5.
3. `NEXT_LOCALE` cookie that is missing, empty, wrongly cased (`"EN"`) or unsupported (`"fr"`) must fall back to `id`. Pinned in Task 6.
4. Desktop Safari on macOS (`Macintosh`, 0 touch points) must not be treated as iOS; iPadOS (`Macintosh`, touch points > 1) and iOS Chrome (`CriOS`) must be. Android Chrome must not be iOS. Pinned in Task 5.
5. A logged-out client fetching `/manifest.webmanifest` or an icon must not be redirected to `/login`. Pinned in Task 4.

---

### Task 1: Theme constants and root layout meta

**Files:**
- Create: `lib/pwa/theme.ts`
- Modify: `app/layout.tsx`
- Test: `tests/unit/pwa-theme.test.ts`

**Interfaces:**
- Produces: `export const THEME_COLOR = "#051f67"`, `export const BACKGROUND_COLOR = "#f5fbff"` (both `string`), used by Task 3 and by `app/layout.tsx`.

- [ ] **Step 1: Write the failing test** `tests/unit/pwa-theme.test.ts`: `THEME_COLOR` equals `"#051f67"`, `BACKGROUND_COLOR` equals `"#f5fbff"`, and `app/layout.tsx` exports `viewport` with `themeColor === THEME_COLOR` and `metadata.appleWebApp` equal to `{ capable: true, title: "Twogether", statusBarStyle: "default" }` (import `viewport` and `metadata` from `@/app/layout`; if importing the layout fails under Vitest because of `next/font/google`, `vi.mock("next/font/google", ...)` returning `{ variable: "", className: "" }` objects).
- [ ] **Step 2: Run** `npx vitest run tests/unit/pwa-theme.test.ts`. Expected: FAIL, module not found.
- [ ] **Step 3: Create `lib/pwa/theme.ts`** with the two constants. In `app/layout.tsx` add `export const viewport: Viewport = { themeColor: THEME_COLOR }` (type from `next`) and add `appleWebApp` to the existing `metadata`. Do not add a manifest `<link>`; the file convention adds it.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `git add lib/pwa/theme.ts app/layout.tsx tests/unit/pwa-theme.test.ts && git commit -m "feat(pwa): theme constants, viewport and apple web app meta"`

### Task 2: Icons

**Files:**
- Create: `scripts/generate-pwa-icons.mjs`, `public/icons/icon-192.png`, `public/icons/icon-512.png`, `public/icons/icon-maskable-512.png`
- Test: `tests/unit/pwa-icons.test.ts`

**Interfaces:**
- Produces: the three files at the served paths `/icons/icon-192.png`, `/icons/icon-512.png`, `/icons/icon-maskable-512.png`.

- [ ] **Step 1: Write the failing test** `tests/unit/pwa-icons.test.ts`: for each file, read the PNG header from `public/icons/<name>` (bytes 16–23 are big-endian width and height) and assert 192×192, 512×512, 512×512, and that the first 8 bytes are the PNG signature.
- [ ] **Step 2: Run** `npx vitest run tests/unit/pwa-icons.test.ts`. Expected: FAIL, ENOENT.
- [ ] **Step 3: Write `scripts/generate-pwa-icons.mjs`** (imports `sharp`; reads `public/brand/jakbar-twogether.jpeg`; writes to `public/icons/`). `any` icons: plain resize to 192 and 512. Maskable: resize the logo to 80% of 512 (410 px), center it on a 512×512 canvas filled with `#f5fbff`. Then run `node scripts/generate-pwa-icons.mjs`.
- [ ] **Step 4: Run** the test. Expected: PASS. Open the three PNGs with the Read tool and confirm the maskable logo has clear margin on all sides.
- [ ] **Step 5: Commit** `git add scripts/generate-pwa-icons.mjs public/icons tests/unit/pwa-icons.test.ts && git commit -m "feat(pwa): generate 192/512 and maskable icons"`

### Task 3: Manifest

**Files:**
- Create: `app/manifest.ts`
- Test: `tests/unit/pwa-manifest.test.ts`

**Interfaces:**
- Consumes: `THEME_COLOR`, `BACKGROUND_COLOR` from `lib/pwa/theme.ts`; icon paths from Task 2.
- Produces: `export default function manifest(): MetadataRoute.Manifest`.

- [ ] **Step 1: Write the failing test** `tests/unit/pwa-manifest.test.ts` on `manifest()` from `@/app/manifest`: `id`, `start_url`, `scope`, `display`, `lang`, `name`, `short_name` equal the Global Constraints values; `theme_color` and `background_color` equal the theme constants; `icons` equals exactly the three entries (`src`, `sizes`, `type: "image/png"`, `purpose` `"any"`, `"any"`, `"maskable"`); every `icons[].src` exists under `public/`; `description` is a non-empty string.
- [ ] **Step 2: Run** `npx vitest run tests/unit/pwa-manifest.test.ts`. Expected: FAIL, module not found.
- [ ] **Step 3: Implement `app/manifest.ts`.** No request-time APIs, so Next caches it. `description`: reuse the root layout wording "Badminton community operations platform".
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `git add app/manifest.ts tests/unit/pwa-manifest.test.ts && git commit -m "feat(pwa): add web app manifest"`

### Task 4: Proxy matcher and robots coverage

**Files:**
- Modify: `proxy.ts` (the `config.matcher` string only)
- Modify: `tests/unit/proxy-is-protected.test.ts`, `tests/unit/robots.test.ts`
- Test: `tests/unit/proxy-matcher.test.ts` (new)

**Interfaces:**
- Consumes: `isProtected`, `config` exported from `@/proxy`; `DISALLOWED_PATHS` from `@/lib/seo/robots-paths`.

- [ ] **Step 1: Write the failing tests.**
  - `proxy-is-protected.test.ts`: add rows `["/manifest.webmanifest", false]`, `["/icons/icon-192.png", false]`, `["/icons/icon-512.png", false]`, `["/icons/icon-maskable-512.png", false]`.
  - `proxy-matcher.test.ts`: build `new RegExp("^" + config.matcher[0] + "$")`; assert it does not match `/manifest.webmanifest` nor the three icon paths, and does match `/dashboard`, `/`, `/en/about`.
  - `robots.test.ts`: assert no `DISALLOWED_PATHS` entry is a prefix of `/manifest.webmanifest`, `/icons/icon-192.png`, `/icons/icon-512.png`, `/icons/icon-maskable-512.png`.
- [ ] **Step 2: Run** `npx vitest run tests/unit/proxy-matcher.test.ts tests/unit/proxy-is-protected.test.ts tests/unit/robots.test.ts`. Expected: matcher test FAILS on `/manifest.webmanifest`; the others pass.
- [ ] **Step 3: In `proxy.ts`**, add `manifest\\.webmanifest$` as another exclusion alternative inside the matcher's negative lookahead, and add it to the explanatory list above the matcher only if that block already lists exclusions (no new comments otherwise).
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** with `git add -p proxy.ts tests/unit/proxy-is-protected.test.ts` (PWA hunks only) plus `git add tests/unit/proxy-matcher.test.ts tests/unit/robots.test.ts && git commit -m "test(pwa): keep manifest and icons out of proxy auth and robots"`

### Task 5: Install decision helpers

**Files:**
- Create: `lib/pwa/install.ts`
- Test: `tests/unit/pwa-install.test.ts`

**Interfaces:**
- Produces:
  - `export const INSTALL_DISMISS_KEY = "pwa-install-dismissed"`
  - `export const INSTALLED_MARKER = "installed"`
  - `export const DISMISS_WINDOW_MS = 30 * 24 * 60 * 60 * 1000`
  - `export function detectIos(userAgent: string, maxTouchPoints: number): boolean`
  - `export function isStandaloneDisplay(matchesStandalone: boolean, navigatorStandalone: boolean | undefined): boolean`
  - `export function isDismissed(raw: string | null, now: number): boolean`
  - `export function readDismissal(storage: Pick<Storage, "getItem"> | null, now: number): boolean` (never throws)
  - `export function writeDismissal(storage: Pick<Storage, "setItem"> | null, value: string): void` (never throws)

- [ ] **Step 1: Write the failing tests** `tests/unit/pwa-install.test.ts`:
  - `detectIos`: iPhone UA → true; iPad UA → true; `CriOS` iPhone UA → true; `Macintosh` UA with 5 touch points → true; `Macintosh` UA with 0 → false; Android Chrome UA → false; desktop Firefox UA → false.
  - `isStandaloneDisplay`: `(true, undefined)` true; `(false, true)` true; `(false, undefined)` false; `(false, false)` false.
  - `isDismissed(raw, now)`: `INSTALLED_MARKER` → true; `String(now - DISMISS_WINDOW_MS + 1)` → true; `String(now - DISMISS_WINDOW_MS - 1)` → false; `String(now + 1000)` (future) → false; `"abc"`, `""`, `"-5"`, `null` → false.
  - `readDismissal`: `null` storage → false; storage whose `getItem` throws → false; storage returning a fresh timestamp → true.
  - `writeDismissal`: `null` storage and throwing `setItem` do not throw; a working storage receives `(INSTALL_DISMISS_KEY, value)`.
- [ ] **Step 2: Run** `npx vitest run tests/unit/pwa-install.test.ts`. Expected: FAIL, module not found.
- [ ] **Step 3: Implement `lib/pwa/install.ts`** to the signatures above. `isDismissed` parses with `Number`, treats non-finite, non-positive or future values as not dismissed.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `git add lib/pwa/install.ts tests/unit/pwa-install.test.ts && git commit -m "feat(pwa): install banner decision helpers"`

### Task 6: Locale resolution and messages

**Files:**
- Create: `lib/pwa/locale.ts`
- Modify: `messages/en.json`, `messages/id.json` (new top-level `pwa` object)
- Test: `tests/unit/pwa-locale.test.ts`, `tests/unit/pwa-messages.test.ts`

**Interfaces:**
- Produces: `export function resolveBannerLocale(cookieValue: string | undefined): "id" | "en"`, backed by `hasLocale(routing.locales, value)` with fallback `routing.defaultLocale`. Message keys `pwa.installTitle`, `pwa.installBody`, `pwa.installAction`, `pwa.iosBody`, `pwa.dismiss`.

- [ ] **Step 1: Write the failing tests.**
  - `pwa-locale.test.ts`: `"en"` → `"en"`, `"id"` → `"id"`, `undefined`, `""`, `"EN"`, `"fr"` → `"id"`.
  - `pwa-messages.test.ts`: both JSON files have `pwa` with exactly the five keys, every value a non-empty string.
- [ ] **Step 2: Run** `npx vitest run tests/unit/pwa-locale.test.ts tests/unit/pwa-messages.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement** `lib/pwa/locale.ts` and add the copy:
  - en: "Install Jakbar Twogether" / "Open it from your home screen, like an app." / "Install" / "Tap Share, then Add to Home Screen." / "Dismiss"
  - id: "Pasang Jakbar Twogether" / "Buka dari layar utama, seperti aplikasi." / "Pasang" / "Ketuk Bagikan, lalu Tambah ke Layar Utama." / "Tutup"
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `git add lib/pwa/locale.ts messages/en.json messages/id.json tests/unit/pwa-locale.test.ts tests/unit/pwa-messages.test.ts && git commit -m "feat(pwa): banner locale resolution and en/id copy"`

### Task 7: Banner component and layout wiring

**Files:**
- Create: `components/pwa/install-banner.tsx` (client), `components/pwa/install-banner-slot.tsx` (server)
- Modify: `app/(app)/layout.tsx` (render `<InstallBannerSlot />` between `</header>` and `<main>`)

**Interfaces:**
- Consumes: everything exported from `lib/pwa/install.ts`, `resolveBannerLocale`, `pwa` messages, `Button` from `@/components/ui/button`, lucide `Download`, `Share`, `X`.
- Produces: `export function InstallBanner(): JSX.Element | null` (no props); `export async function InstallBannerSlot(): Promise<JSX.Element>`.

No unit test: Vitest runs in `node` with no DOM, and the decisions live in Task 5. Verification is typecheck, lint, and the existing suite.

- [ ] **Step 1: Implement `InstallBanner`.** State `"hidden" | "prompt" | "ios"`, initial `"hidden"`. In an effect after mount: if `isStandaloneDisplay(matchMedia("(display-mode: standalone)").matches, navigator.standalone)` or `readDismissal(localStorage, Date.now())` stay hidden (guard `localStorage` access in try/catch to get `null`). Else if `detectIos(navigator.userAgent, navigator.maxTouchPoints)` set `"ios"`. Else listen for `beforeinstallprompt`: `preventDefault()`, keep the event in a ref, set `"prompt"`. Listen for `appinstalled`: `writeDismissal(storage, INSTALLED_MARKER)`, hide. Clean up listeners. Install button calls the kept event's `prompt()`, awaits `userChoice`; `accepted` hides, `dismissed` calls `writeDismissal(storage, String(Date.now()))` and hides. The X button does the same dismissal write and has `aria-label={t("dismiss")}`. Render a non-sticky strip with the Download icon (prompt) or Share icon (ios), `t("installTitle")`, and `t("installBody")` or `t("iosBody")`; token colors only. Define the `BeforeInstallPromptEvent` type locally.
- [ ] **Step 2: Implement `InstallBannerSlot`.** Read the `NEXT_LOCALE` cookie with `cookies()` (read the Next docs: async API), `resolveBannerLocale`, load `messages/<locale>.json`, wrap `<InstallBanner />` in `NextIntlClientProvider locale={locale} messages={{ pwa: messages.pwa }}`, following the pattern in `app/(app)/sessions/[id]/manage/page.tsx`.
- [ ] **Step 3: Wire into `app/(app)/layout.tsx`** and add the import.
- [ ] **Step 4: Run** `npx next typegen && npx tsc --noEmit && npm run lint`. Expected: no errors.
- [ ] **Step 5: Commit** `git add components/pwa "app/(app)/layout.tsx" && git commit -m "feat(pwa): dismissible install banner in the app layout"`

### Task 8: Final verification

- [ ] **Step 1: Run** `npx vitest run`. Expected: all tests pass, including the pre-existing ones.
- [ ] **Step 2: Run** `npx next typegen && npx tsc --noEmit && npm run lint`. Expected: clean.
- [ ] **Step 3: Report** to the user: files added, that no service worker exists, the two proxy-adjacent files that carry unrelated uncommitted changes, and that Lighthouse installability is theirs to run (if it reports a missing service worker, a no-op worker is their scope decision).

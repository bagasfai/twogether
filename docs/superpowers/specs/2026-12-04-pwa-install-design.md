# Installable app (PWA) — design

Date: 2026-12-04
Status: awaiting approval

## Intent

Members and hosts should be able to install Jakbar Twogether to their home screen and open it in a standalone window. Hosts run live sessions from a phone, so one tap from the home screen to the dashboard matters more than a browser tab.

This is a thin layer: a web app manifest, icons, theme meta, and an optional install hint. Nothing more.

## Goals

- `/manifest.webmanifest` is served, valid, and reachable by logged-out clients.
- Icons at 192 and 512 px, plus a maskable variant, so Chrome treats the site as installable and Android launchers do not letterbox the logo.
- Installed launches land on `/dashboard`.
- Chrome/Edge/Android users see an in-app "Install" button; iOS users see the "Share → Add to Home Screen" instruction. Both are dismissible and remembered.
- All new user-visible text exists in `en` and `id`.

## Non-goals and anti-goals

- No service worker, offline cache, push notifications, or background sync.
- No localized manifest (one static file).
- No change to the marketing pages, their SEO, or their static rendering.
- No `profiles.locale` column or migration.
- No shortcuts, screenshots, share targets, or `display_override`.
- Anti-goal: the hint must never block content or nag. If it can annoy someone who said no, it is wrong.

Drift flag: the registration and waitlist rules in CLAUDE.md depend on atomic RPCs and realtime. Any service worker that caches or queues writes would break them. A service worker stays out unless a later, explicit decision brings it in.

## Constraints

- Next.js in this repo has breaking changes. The builder reads `node_modules/next/dist/docs/01-app/03-api-reference/03-file-conventions/01-metadata/manifest.md` and the `viewport` docs before writing code.
- No new dependencies without asking. `sharp` exists in `node_modules` (transitive via Next). If it is not declared in `package.json`, the icon script needs the user's approval to add it as a devDependency, or the user generates the PNGs by hand.
- No explanatory comments in code.
- Do not run the app. The dev server is already on port 3000.
- Verification: unit tests, `npm run lint`, `npx next typegen && npx tsc --noEmit`. The user runs the Lighthouse installability check.

## Approaches considered

Each was decided with the user.

**start_url.** `/dashboard` (chosen), `/` (every launch shows a landing page to people who already use the app), `/sessions` (public, not personal). Logged-out launch goes through the existing `proxy.ts` redirect to `/login?next=/dashboard`, which already works. `scope` is `/`, because marketing and `(app)` share the origin.

**Manifest localization.** One static manifest (chosen); a locale-aware `manifest.ts` reading the cookie (dynamic, uncached, and the installed app freezes the install-time locale anyway); two manifest files with distinct ids (most moving parts, least gain). `name` is a brand name, so it needs no translation. The only visible cost is that Chrome's Android install dialog shows an English `description` to Indonesian users.

**Install hint.** Dismissible banner in the `(app)` layout (chosen); no hint (iOS users get no cue); an "Install app" row on the profile page only (nobody finds it). Banner placement means only signed-in members and hosts see it, and marketing pages are untouched.

**Banner locale.** `(app)` has no `NextIntlClientProvider` and its chrome is English-only today. Chosen: read the `NEXT_LOCALE` cookie in the `(app)` layout, fall back to the default locale `id`. Rejected: a `profiles.locale` column (migration, settings UI, type regeneration — far outside a thin layer) and English-only copy (breaks the both-locales constraint).

## Design

### Manifest — `app/manifest.ts`

Static: no request-time APIs, so Next caches it.

- `id: "/"`, `start_url: "/dashboard"`, `scope: "/"`, `display: "standalone"`, `lang: "en"`.
- `name: "Jakbar Twogether"`, `short_name: "Twogether"` (my call: the full name truncates under most home-screen icons).
- `description`: one short English line (my call; reuse the wording of the root layout description).
- `theme_color`: the navy from `globals.css` (`oklch(28% 0.13 264)`). `background_color`: the page background from `globals.css`. The builder converts both to sRGB hex once and keeps them in a single constants module that both the manifest and the root `viewport` import, so they cannot drift.
- `icons`: `/icons/icon-192.png` (192, `any`), `/icons/icon-512.png` (512, `any`), `/icons/icon-maskable-512.png` (512, `maskable`). The maskable entry is separate; do not combine `any maskable` on one file.

### Icons — `public/icons/`

A one-off script, `scripts/generate-pwa-icons.mjs`, builds the three PNGs from `public/brand/jakbar-twogether.jpeg` (640 px) and the outputs are committed. The `any` icons are a straight resize. The maskable icon places the logo inside the central ~80% safe zone on a solid `background_color` canvas, so launcher masks do not crop it. `app/icon.png` (96) and `app/apple-icon.png` (180) stay as they are; the `apple-icon` is what iOS uses for the home screen.

### Root layout — `app/layout.tsx`

- Export `viewport: Viewport` with `themeColor` from the shared constant.
- Add `appleWebApp` to `metadata`: `capable: true`, `title: "Twogether"`, `statusBarStyle: "default"` (my call: `black-translucent` would draw under the status bar and need safe-area padding in the navy header).
- The manifest `<link>` is added automatically by the `app/manifest.ts` file convention; do not add it by hand.

### Proxy and robots

- `proxy.ts` matcher: add `manifest\\.webmanifest` to the exclusion list so the manifest request does not trigger a Supabase `updateSession` call. Without the change nothing breaks: `isProtected` and `isMarketingPath` both return false for it, so it is not redirected. The change only removes a wasted call.
- `/icons/*.png` is already excluded by the image-extension rule in the matcher.
- `lib/seo/robots-paths.ts`: no change. Nothing in `DISALLOWED_PATHS` covers the manifest or `/icons`.
- Tests:
  - `tests/unit/proxy-is-protected.test.ts`: `/manifest.webmanifest`, `/icons/icon-192.png`, `/icons/icon-512.png`, `/icons/icon-maskable-512.png` return false.
  - A new matcher test: the exported `config.matcher` pattern does not match `/manifest.webmanifest` or the three icon paths, and still matches `/dashboard`.
  - `tests/unit/robots.test.ts`: no entry in `DISALLOWED_PATHS` is a prefix of `/manifest.webmanifest` or `/icons/`.

### Install banner

Files:
- `components/pwa/install-banner.tsx` — client component.
- `lib/pwa/install.ts` — pure functions the component calls, so they are unit-testable: platform detection, standalone detection, dismissal-window check.
- `app/(app)/layout.tsx` — renders the banner between `</header>` and `<main>`.

Behavior:
- Renders nothing on the server and on first client render; decides in an effect after mount (avoids hydration mismatch).
- Hidden when already standalone: `matchMedia("(display-mode: standalone)")` or iOS `navigator.standalone`.
- Hidden when dismissed within the last 30 days, or permanently after `appinstalled`. Stored in `localStorage` under one key as a timestamp or an `installed` marker. If `localStorage` throws (private mode), treat as not dismissed and do not crash.
- Chrome/Edge/Android: listens for `beforeinstallprompt`, calls `preventDefault()`, keeps the event, and shows an "Install" button. Click calls `prompt()`. An accepted outcome hides the banner; a dismissed outcome records the dismissal.
- iOS (iPhone, iPad, including iPadOS reporting as Macintosh with touch): shows the instruction "Tap Share, then Add to Home Screen" with a Share icon. There is no button, because iOS has no programmatic install.
- Any other browser (Firefox, desktop Safari): shows nothing.
- A dismiss button with an accessible label closes the banner and records the dismissal.
- The banner is a non-sticky strip below the header. It adds one row of height when it appears; accepted.
- Built from shadcn `Button`, lucide `Download`, `Share` and `X` icons, and existing color tokens. No new shadcn component and no dependency.

Locale and copy:
- The `(app)` layout reads the `NEXT_LOCALE` cookie, validates it with `hasLocale(routing.locales, value)`, and falls back to `routing.defaultLocale` (`id`).
- It loads `messages/<locale>.json`, picks only the `pwa` namespace, and wraps just the banner in `NextIntlClientProvider locale messages={{ pwa }}`, as `manage/page.tsx` does for the gallery. The rest of `(app)` is untouched.
- New keys in both `messages/en.json` and `messages/id.json` under `pwa`: install title, Chrome body, install action, iOS body, dismiss label.

### Tests

- Unit: `lib/pwa/install.ts` (platform detection for iPhone, iPadOS-as-Mac, Android Chrome, desktop Firefox; dismissal window at 29 and 31 days; corrupted `localStorage` value; installed marker).
- Unit: `app/manifest.ts` output (`start_url`, `scope`, `display`, three icons with the right `purpose` values, hex colors match the shared constant).
- Unit: `en.json` and `id.json` both contain every `pwa` key.
- Proxy, matcher and robots tests as listed above.

## Known limitations (accepted, no work planned)

- iOS home-screen apps use storage separate from Safari, so a member signs in again inside the installed app.
- Links that open in the system browser (for example email verification or password reset links from Resend) leave the installed window.
- Locale in the banner follows the cookie from the marketing site. Someone who installs and launches without ever visiting marketing gets `id`.

## Risks to verify

- Whether Chrome's current installability criteria still require a service worker or fetch handler. The user's Lighthouse run decides. If it reports "not installable" for that reason, a no-op service worker becomes a scope decision for the user, not something to add silently.

## Left to the builder

- Hex values for the two theme colors.
- The 30-day window and localStorage key name.
- Exact copy wording in `en` and `id`.
- The maskable safe-zone padding amount.
- Whether `sharp` is a declared dependency (ask before adding).

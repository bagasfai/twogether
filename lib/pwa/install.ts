export const INSTALL_DISMISS_KEY = "pwa-install-dismissed";
export const INSTALLED_MARKER = "installed";
export const DISMISS_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;

export function detectIos(userAgent: string, maxTouchPoints: number): boolean {
  if (/iPhone|iPad|iPod|CriOS/.test(userAgent)) return true;
  return /Macintosh/.test(userAgent) && maxTouchPoints > 1;
}

export function isStandaloneDisplay(
  matchesStandalone: boolean,
  navigatorStandalone: boolean | undefined,
): boolean {
  return matchesStandalone || navigatorStandalone === true;
}

export function isDismissed(raw: string | null, now: number): boolean {
  if (raw === INSTALLED_MARKER) return true;
  if (raw === null || raw === "") return false;
  const at = Number(raw);
  if (!Number.isFinite(at) || at <= 0 || at > now) return false;
  return now - at < DISMISS_WINDOW_MS;
}

export function readDismissal(
  storage: Pick<Storage, "getItem"> | null,
  now: number,
): boolean {
  if (!storage) return false;
  try {
    return isDismissed(storage.getItem(INSTALL_DISMISS_KEY), now);
  } catch {
    return false;
  }
}

export function writeDismissal(
  storage: Pick<Storage, "setItem"> | null,
  value: string,
): void {
  if (!storage) return;
  try {
    storage.setItem(INSTALL_DISMISS_KEY, value);
  } catch {
    return;
  }
}

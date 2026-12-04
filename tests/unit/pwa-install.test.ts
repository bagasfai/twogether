import { describe, expect, it } from "vitest";
import {
  DISMISS_WINDOW_MS,
  INSTALLED_MARKER,
  INSTALL_DISMISS_KEY,
  detectIos,
  isDismissed,
  isStandaloneDisplay,
  readDismissal,
  writeDismissal,
} from "@/lib/pwa/install";

const IPHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1";
const IPAD =
  "Mozilla/5.0 (iPad; CPU OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1";
const IOS_CHROME =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/123.0.6312.52 Mobile/15E148 Safari/604.1";
const MAC =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15";
const ANDROID =
  "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Mobile Safari/537.36";
const FIREFOX = "Mozilla/5.0 (X11; Linux x86_64; rv:124.0) Gecko/20100101 Firefox/124.0";

describe("detectIos", () => {
  it.each([
    ["iPhone", IPHONE, 5, true],
    ["iPad", IPAD, 5, true],
    ["iOS Chrome", IOS_CHROME, 5, true],
    ["iPadOS reporting as Macintosh", MAC, 5, true],
    ["desktop Safari on macOS", MAC, 0, false],
    ["Android Chrome", ANDROID, 5, false],
    ["desktop Firefox", FIREFOX, 0, false],
  ])("%s", (_name, ua, touch, expected) => {
    expect(detectIos(ua, touch)).toBe(expected);
  });
});

describe("isStandaloneDisplay", () => {
  it.each([
    [true, undefined, true],
    [false, true, true],
    [false, undefined, false],
    [false, false, false],
  ])("(%s, %s) is %s", (media, nav, expected) => {
    expect(isStandaloneDisplay(media, nav)).toBe(expected);
  });
});

describe("isDismissed", () => {
  const now = 1_800_000_000_000;

  it("treats the installed marker as dismissed", () => {
    expect(isDismissed(INSTALLED_MARKER, now)).toBe(true);
  });

  it("is dismissed just inside the window", () => {
    expect(isDismissed(String(now - DISMISS_WINDOW_MS + 1), now)).toBe(true);
  });

  it("is not dismissed just outside the window", () => {
    expect(isDismissed(String(now - DISMISS_WINDOW_MS - 1), now)).toBe(false);
  });

  it("is not dismissed for a timestamp in the future", () => {
    expect(isDismissed(String(now + 1000), now)).toBe(false);
  });

  it.each(["abc", "", "-5", "0", "NaN", "Infinity", null])(
    "is not dismissed for %j",
    (raw) => {
      expect(isDismissed(raw, now)).toBe(false);
    },
  );
});

describe("readDismissal", () => {
  it("is false for null storage", () => {
    expect(readDismissal(null, Date.now())).toBe(false);
  });

  it("is false when getItem throws", () => {
    const storage = {
      getItem: () => {
        throw new Error("blocked");
      },
    };
    expect(readDismissal(storage, Date.now())).toBe(false);
  });

  it("is true for a fresh timestamp and reads the shared key", () => {
    const now = Date.now();
    const keys: string[] = [];
    const storage = {
      getItem: (key: string) => {
        keys.push(key);
        return String(now - 1000);
      },
    };
    expect(readDismissal(storage, now)).toBe(true);
    expect(keys).toEqual([INSTALL_DISMISS_KEY]);
  });
});

describe("writeDismissal", () => {
  it("does not throw for null storage", () => {
    expect(() => writeDismissal(null, "1")).not.toThrow();
  });

  it("does not throw when setItem throws", () => {
    const storage = {
      setItem: () => {
        throw new Error("quota");
      },
    };
    expect(() => writeDismissal(storage, "1")).not.toThrow();
  });

  it("writes the value under the shared key", () => {
    const calls: Array<[string, string]> = [];
    const storage = { setItem: (k: string, v: string) => void calls.push([k, v]) };
    writeDismissal(storage, "123");
    expect(calls).toEqual([[INSTALL_DISMISS_KEY, "123"]]);
  });
});

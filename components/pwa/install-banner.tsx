"use client";

import { useEffect, useRef, useState } from "react";
import { useTranslations } from "next-intl";
import { Download, Share, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import {
  INSTALLED_MARKER,
  detectIos,
  isStandaloneDisplay,
  readDismissal,
  writeDismissal,
} from "@/lib/pwa/install";

type BeforeInstallPromptEvent = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
};

type BannerState = "hidden" | "prompt" | "ios";

function getStorage(): Storage | null {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
}

export function InstallBanner() {
  const t = useTranslations("pwa");
  const [state, setState] = useState<BannerState>("hidden");
  const deferredPrompt = useRef<BeforeInstallPromptEvent | null>(null);

  useEffect(() => {
    const storage = getStorage();
    const standalone = isStandaloneDisplay(
      window.matchMedia("(display-mode: standalone)").matches,
      (navigator as Navigator & { standalone?: boolean }).standalone,
    );
    if (standalone || readDismissal(storage, Date.now())) return;

    const onInstalled = () => {
      writeDismissal(getStorage(), INSTALLED_MARKER);
      deferredPrompt.current = null;
      setState("hidden");
    };
    window.addEventListener("appinstalled", onInstalled);

    if (detectIos(navigator.userAgent, navigator.maxTouchPoints)) {
      let cancelled = false;
      queueMicrotask(() => {
        if (!cancelled) setState("ios");
      });
      return () => {
        cancelled = true;
        window.removeEventListener("appinstalled", onInstalled);
      };
    }

    const onBeforeInstallPrompt = (event: Event) => {
      event.preventDefault();
      deferredPrompt.current = event as BeforeInstallPromptEvent;
      setState("prompt");
    };
    window.addEventListener("beforeinstallprompt", onBeforeInstallPrompt);

    return () => {
      window.removeEventListener("beforeinstallprompt", onBeforeInstallPrompt);
      window.removeEventListener("appinstalled", onInstalled);
    };
  }, []);

  function dismiss() {
    writeDismissal(getStorage(), String(Date.now()));
    setState("hidden");
  }

  async function install() {
    const event = deferredPrompt.current;
    if (!event) return;
    await event.prompt();
    const { outcome } = await event.userChoice;
    deferredPrompt.current = null;
    if (outcome === "accepted") {
      setState("hidden");
    } else {
      dismiss();
    }
  }

  if (state === "hidden") return null;

  const Icon = state === "prompt" ? Download : Share;

  return (
    <div className="border-b bg-card px-4 py-2 text-sm sm:px-6">
      <div className="mx-auto flex max-w-6xl items-center gap-3">
        <Icon className="size-4 shrink-0 text-navy" aria-hidden="true" />
        <div className="min-w-0 flex-1">
          <p className="font-medium text-foreground">{t("installTitle")}</p>
          <p className="text-muted-foreground">
            {state === "prompt" ? t("installBody") : t("iosBody")}
          </p>
        </div>
        {state === "prompt" && (
          <Button type="button" size="sm" onClick={install}>
            {t("installAction")}
          </Button>
        )}
        <Button
          type="button"
          variant="ghost"
          size="icon"
          onClick={dismiss}
          aria-label={t("dismiss")}
        >
          <X aria-hidden="true" />
        </Button>
      </div>
    </div>
  );
}

import { hasLocale } from "next-intl";
import { routing } from "@/i18n/routing";

export function resolveBannerLocale(cookieValue: string | undefined): "id" | "en" {
  return hasLocale(routing.locales, cookieValue) ? cookieValue : routing.defaultLocale;
}

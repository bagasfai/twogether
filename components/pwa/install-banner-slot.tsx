import { cookies } from "next/headers";
import { NextIntlClientProvider } from "next-intl";
import { InstallBanner } from "@/components/pwa/install-banner";
import { resolveBannerLocale } from "@/lib/pwa/locale";

export async function InstallBannerSlot() {
  const cookieStore = await cookies();
  const locale = resolveBannerLocale(cookieStore.get("NEXT_LOCALE")?.value);
  const messages = (await import(`../../messages/${locale}.json`)).default;

  return (
    <NextIntlClientProvider locale={locale} messages={{ pwa: messages.pwa }}>
      <InstallBanner />
    </NextIntlClientProvider>
  );
}

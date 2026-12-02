"use client";

import { useEffect } from "react";
import { useTranslations } from "next-intl";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { toast } from "sonner";

export function AccountDeletedNotice() {
  const t = useTranslations("accountDeleted");
  const params = useSearchParams();
  const pathname = usePathname();
  const router = useRouter();
  const flagged = params.get("account") === "deleted";

  useEffect(() => {
    if (!flagged) return;
    toast.success(t("message"));
    const next = new URLSearchParams(params.toString());
    next.delete("account");
    const query = next.toString();
    router.replace(query ? `${pathname}?${query}` : pathname, { scroll: false });
  }, [flagged, params, pathname, router, t]);

  return null;
}

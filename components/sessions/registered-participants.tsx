"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { Badge } from "@/components/ui/badge";
import { UserAvatar } from "@/components/ui/user-avatar";
import { onRosterChanged } from "@/lib/sessions/roster-changed";
import type { PublicRosterEntry } from "@/lib/dal/participants";
import type { Database } from "@/types/supabase";

type ParticipantStatus = Database["public"]["Enums"]["participant_status"];

const PARTICIPANT_STATUS_MEMBERSHIP = {
  confirmed: true,
  waiting_list: true,
  cancelled: true,
} satisfies Record<ParticipantStatus, true>;

const PARTICIPANT_STATUSES = Object.keys(PARTICIPANT_STATUS_MEMBERSHIP) as ParticipantStatus[];

function isPublicRosterEntry(value: unknown): value is PublicRosterEntry {
  if (typeof value !== "object" || value === null) return false;
  const row = value as Record<string, unknown>;
  return (
    typeof row.status === "string" &&
    (PARTICIPANT_STATUSES as readonly string[]).includes(row.status) &&
    typeof row.registeredAt === "string" &&
    (row.fullName === null || typeof row.fullName === "string") &&
    (row.avatarUrl == null || typeof row.avatarUrl === "string") &&
    typeof row.isFormerMember === "boolean"
  );
}

function isParticipantsResponse(value: unknown): value is { participants: PublicRosterEntry[] | null } {
  if (typeof value !== "object" || value === null) return false;
  const row = value as Record<string, unknown>;
  return row.participants === null || (Array.isArray(row.participants) && row.participants.every(isPublicRosterEntry));
}

type State =
  | { kind: "loading" }
  | { kind: "anonymous" }
  | { kind: "ready"; entries: PublicRosterEntry[] };

export function RegisteredParticipants({ sessionId }: { sessionId: string }) {
  const t = useTranslations("participants");
  const [state, setState] = useState<State>({ kind: "loading" });

  useEffect(() => {
    let cancelled = false;

    const load = () =>
      fetch(`/api/sessions/${sessionId}/participants`)
        .then(async (response) => {
          if (cancelled) return;
          if (response.status === 401) {
            setState({ kind: "anonymous" });
            return;
          }
          const body: unknown = await response.json();
          if (cancelled) return;
          if (!isParticipantsResponse(body) || !body.participants) {
            setState({ kind: "ready", entries: [] });
            return;
          }
          setState({ kind: "ready", entries: body.participants });
        })
        .catch(() => {
          if (!cancelled) setState({ kind: "ready", entries: [] });
        });

    load();
    // refetch without flashing the skeleton -- the old list stays until the new one lands
    const unsubscribe = onRosterChanged(sessionId, load);

    return () => {
      cancelled = true;
      unsubscribe();
    };
  }, [sessionId]);

  if (state.kind === "loading") {
    return <div className="h-24 w-full animate-pulse rounded-lg bg-muted" />;
  }

  if (state.kind === "anonymous") {
    return <p className="text-sm text-muted-foreground">{t("loginToView")}</p>;
  }

  if (state.entries.length === 0) {
    return <p className="text-sm text-muted-foreground">{t("empty")}</p>;
  }

  const confirmed = state.entries.filter((entry) => entry.status === "confirmed");
  const waitlisted = state.entries.filter((entry) => entry.status === "waiting_list");

  return (
    <div className="flex flex-col gap-3">
      <h2 className="font-display text-2xl font-bold uppercase italic leading-none tracking-tight">
        {t("registered")} <span className="tabular-nums text-muted-foreground">({confirmed.length})</span>
      </h2>
      <ul className="flex flex-col gap-2">
        {confirmed.map((entry, index) => (
          <li key={index} className="flex items-center justify-between rounded-lg border p-3">
            <span className="flex min-w-0 items-center gap-2">
              <UserAvatar name={entry.fullName} src={entry.avatarUrl} size="sm" />
              <span className="truncate text-sm font-medium">{entry.isFormerMember ? t("formerMember") : (entry.fullName ?? t("unnamed"))}</span>
            </span>
            <Badge variant="success">{t("confirmedBadge")}</Badge>
          </li>
        ))}
        {waitlisted.map((entry, index) => (
          <li key={confirmed.length + index} className="flex items-center justify-between rounded-lg border p-3">
            <span className="flex min-w-0 items-center gap-2">
              <UserAvatar name={entry.fullName} src={entry.avatarUrl} size="sm" />
              <span className="truncate text-sm font-medium">{entry.isFormerMember ? t("formerMember") : (entry.fullName ?? t("unnamed"))}</span>
            </span>
            <Badge variant="warning">{t("waitlistBadge")}</Badge>
          </li>
        ))}
      </ul>
    </div>
  );
}

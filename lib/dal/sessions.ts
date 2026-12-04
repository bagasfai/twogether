import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/dal/user";
import type { Database } from "@/types/supabase";

export type SessionStatus = Database["public"]["Enums"]["session_status"];
export type SessionKind = Database["public"]["Enums"]["session_kind"];

export type HostedSession = {
  id: string;
  title: string;
  description: string | null;
  startsAt: string;
  endsAt: string;
  location: string;
  locationUrl: string | null;
  maxParticipants: number;
  waitlistCapacity: number;
  courtCount: number;
  price: number | null;
  status: SessionStatus;
  registrationState: "closed" | "open";
  kind: SessionKind;
  premiumSurchargeIdr: number;
  coachCount: number | null;
  seatsPerCoach: number | null;
};

export type HostSessionDetail = HostedSession & {
  seriesId: string | null;
  seriesTitle: string | null;
};

const COLUMNS =
  "id, title, description, starts_at, ends_at, location, location_url, max_participants, waitlist_capacity, court_count, price, status, registration_state, kind, premium_surcharge_idr, coach_count, seats_per_coach";

type Row = {
  id: string;
  title: string;
  description: string | null;
  starts_at: string;
  ends_at: string;
  location: string;
  location_url: string | null;
  max_participants: number;
  waitlist_capacity: number;
  court_count: number;
  price: number | null;
  status: SessionStatus;
  registration_state: "closed" | "open";
  kind: SessionKind;
  premium_surcharge_idr: number;
  coach_count: number | null;
  seats_per_coach: number | null;
};

function toHostedSession(row: Row): HostedSession {
  return {
    id: row.id,
    title: row.title,
    description: row.description,
    startsAt: row.starts_at,
    endsAt: row.ends_at,
    location: row.location,
    locationUrl: row.location_url,
    maxParticipants: row.max_participants,
    waitlistCapacity: row.waitlist_capacity,
    courtCount: row.court_count,
    price: row.price,
    status: row.status,
    registrationState: row.registration_state,
    kind: row.kind,
    premiumSurchargeIdr: row.premium_surcharge_idr,
    coachCount: row.coach_count,
    seatsPerCoach: row.seats_per_coach,
  };
}

// Excludes completed/cancelled -- this powers "sessions you host" on the
// dashboard, meant to surface what a host still needs to act on, soonest
// first, not a full history.
export async function listMyHostedSessions(): Promise<HostedSession[]> {
  const user = await getCurrentUser();
  if (!user) return [];

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("sessions")
    .select(`${COLUMNS}, session_hosts!inner(user_id)`)
    .eq("session_hosts.user_id", user.id)
    .in("status", ["draft", "scheduled", "live"])
    .order("starts_at", { ascending: true });

  if (error) throw error;
  return (data ?? []).map((row) => toHostedSession(row as unknown as Row));
}

// Returns null when the caller is not a host of this session. For a DRAFT
// session that is RLS: sessions_select_public_or_host hides drafts from
// non-hosts outright. For scheduled/live/completed sessions it is NOT RLS --
// sessions_select_public_or_host returns those rows to everyone, and
// session_hosts_select_authenticated is `using (true)`, so the `!inner` join
// against session_hosts matches for every host of every session, not just
// this caller. The `.eq("session_hosts.user_id", user.id)` below is the only
// thing scoping the result to the caller in that case -- it is
// application-level, not RLS, and it is load-bearing. Do not remove it as a
// "simplification": doing so would let any host read any other host's roster
// for a non-draft session.
export async function getHostSession(id: string): Promise<HostSessionDetail | null> {
  const user = await getCurrentUser();
  if (!user) return null;

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("sessions")
    .select(`${COLUMNS}, series_id, session_series(title), session_hosts!inner(user_id)`)
    .eq("id", id)
    .eq("session_hosts.user_id", user.id)
    .maybeSingle();

  if (error) throw error;
  if (!data) return null;
  return {
    ...toHostedSession(data as unknown as Row),
    seriesId: data.series_id,
    seriesTitle: data.session_series?.title ?? null,
  };
}

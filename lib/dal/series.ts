import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/dal/user";
import { jakartaDateString } from "@/lib/format/datetime";
import type { Database } from "@/types/supabase";
import type { SessionKind, SessionStatus } from "@/lib/dal/sessions";

export type SeriesStatus = Database["public"]["Enums"]["series_status"];
export type SeriesHostRole = Database["public"]["Enums"]["session_host_role"];

export type SeriesSummary = {
  id: string;
  title: string;
  location: string;
  kind: SessionKind;
  status: SeriesStatus;
  weekday: number | null;
  startTime: string;
  endTime: string;
  firstDate: string;
  endsOn: string | null;
  lastError: string | null;
  nextDraftDate: string | null;
};

export type SeriesDetail = {
  id: string;
  title: string;
  description: string | null;
  location: string;
  locationUrl: string | null;
  price: number | null;
  kind: SessionKind;
  premiumSurchargeIdr: number;
  coachCount: number | null;
  seatsPerCoach: number | null;
  courtCount: number;
  maxParticipants: number;
  waitlistCapacity: number;
  startTime: string;
  endTime: string;
  firstDate: string;
  endsOn: string | null;
  weekday: number | null;
  status: SeriesStatus;
  createdBy: string | null;
  lastError: string | null;
  lastErrorAt: string | null;
  stoppedAt: string | null;
};

export type SeriesOccurrence = {
  date: string;
  sessionId: string | null;
  status: SessionStatus | null;
  skipped: boolean;
};

export type SeriesHost = {
  userId: string;
  fullName: string | null;
  role: SeriesHostRole;
  addedAt: string;
};

const DETAIL_COLUMNS =
  "id, title, description, location, location_url, price, kind, premium_surcharge_idr, coach_count, seats_per_coach, court_count, max_participants, waitlist_capacity, start_time, end_time, first_date, ends_on, weekday, status, created_by, last_error, last_error_at, stopped_at";

function toWallClock(value: string): string {
  return value.slice(0, 5);
}

export async function listSeries(): Promise<SeriesSummary[]> {
  const user = await getCurrentUser();
  if (!user) return [];

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("session_series")
    .select(
      "id, title, location, kind, status, weekday, start_time, end_time, first_date, ends_on, last_error, sessions(occurrence_date)",
    )
    .eq("sessions.status", "draft")
    .gte("sessions.occurrence_date", jakartaDateString())
    .order("created_at", { ascending: false })
    .order("occurrence_date", { ascending: true, referencedTable: "sessions" })
    .limit(1, { referencedTable: "sessions" });

  if (error) throw error;

  return (data ?? []).map((row) => ({
    id: row.id,
    title: row.title,
    location: row.location,
    kind: row.kind,
    status: row.status,
    weekday: row.weekday,
    startTime: toWallClock(row.start_time),
    endTime: toWallClock(row.end_time),
    firstDate: row.first_date,
    endsOn: row.ends_on,
    lastError: row.last_error,
    nextDraftDate: row.sessions[0]?.occurrence_date ?? null,
  }));
}

export async function getSeries(id: string): Promise<SeriesDetail | null> {
  const user = await getCurrentUser();
  if (!user) return null;

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("session_series")
    .select(DETAIL_COLUMNS)
    .eq("id", id)
    .maybeSingle();

  if (error) throw error;
  if (!data) return null;

  return {
    id: data.id,
    title: data.title,
    description: data.description,
    location: data.location,
    locationUrl: data.location_url,
    price: data.price,
    kind: data.kind,
    premiumSurchargeIdr: data.premium_surcharge_idr,
    coachCount: data.coach_count,
    seatsPerCoach: data.seats_per_coach,
    courtCount: data.court_count,
    maxParticipants: data.max_participants,
    waitlistCapacity: data.waitlist_capacity,
    startTime: toWallClock(data.start_time),
    endTime: toWallClock(data.end_time),
    firstDate: data.first_date,
    endsOn: data.ends_on,
    weekday: data.weekday,
    status: data.status,
    createdBy: data.created_by,
    lastError: data.last_error,
    lastErrorAt: data.last_error_at,
    stoppedAt: data.stopped_at,
  };
}

export async function listSeriesOccurrences(id: string): Promise<SeriesOccurrence[]> {
  const user = await getCurrentUser();
  if (!user) return [];

  const today = jakartaDateString();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("session_series")
    .select("sessions(id, status, occurrence_date), series_skips(occurrence_date)")
    .eq("id", id)
    .gte("sessions.occurrence_date", today)
    .gte("series_skips.occurrence_date", today)
    .maybeSingle();

  if (error) throw error;
  if (!data) return [];

  const byDate = new Map<string, SeriesOccurrence>();
  for (const session of data.sessions) {
    if (!session.occurrence_date) continue;
    byDate.set(session.occurrence_date, {
      date: session.occurrence_date,
      sessionId: session.id,
      status: session.status,
      skipped: false,
    });
  }
  for (const skip of data.series_skips) {
    const existing = byDate.get(skip.occurrence_date);
    if (existing) existing.skipped = true;
    else byDate.set(skip.occurrence_date, { date: skip.occurrence_date, sessionId: null, status: null, skipped: true });
  }

  return [...byDate.values()].sort((a, b) => a.date.localeCompare(b.date));
}

export async function listSeriesHosts(id: string): Promise<SeriesHost[]> {
  const user = await getCurrentUser();
  if (!user) return [];

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("series_hosts")
    .select("user_id, role, added_at, profiles(full_name)")
    .eq("series_id", id)
    .order("added_at", { ascending: true });

  if (error) throw error;

  return (data ?? []).map((row) => ({
    userId: row.user_id,
    fullName: row.profiles?.full_name ?? null,
    role: row.role,
    addedAt: row.added_at,
  }));
}

export type SeriesHostCandidate = {
  userId: string;
  fullName: string | null;
};

export async function listSeriesHostCandidates(): Promise<SeriesHostCandidate[]> {
  const user = await getCurrentUser();
  if (!user || user.role === "member") return [];

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("profiles")
    .select("id, full_name")
    .in("role", ["host", "admin"])
    .order("full_name", { ascending: true });

  if (error) throw error;

  return (data ?? []).map((row) => ({ userId: row.id, fullName: row.full_name }));
}

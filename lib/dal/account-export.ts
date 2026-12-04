import "server-only";

import { createClient } from "@/lib/supabase/server";
import { createServiceClient } from "@/lib/supabase/service";
import { galleryPhotoUrl } from "@/lib/gallery/url";

export type AccountExport = {
  account: {
    email: string | null;
    created_at: string | null;
    last_sign_in_at: string | null;
  };
  profile: {
    full_name: string | null;
    gender: string | null;
    avatar_url: string | null;
    email_reminders: boolean;
    role: string;
  } | null;
  private: { phone: string | null } | null;
  skill_level: { level: string; updated_at: string } | null;
  participations: Record<string, unknown>[];
  guests_registered: Record<string, unknown>[];
  matches: Record<string, unknown>[];
  memberships: Record<string, unknown>[];
  series: Record<string, unknown>[];
  gallery_uploads: Record<string, unknown>[];
};

const SESSION_FIELDS = "sessions(title, starts_at, location)";
const PARTICIPANT_FIELDS =
  "id, status, registered_at, cancelled_at, checked_in_at, paid_at, no_show_at, is_premium";

function must<T>(result: { data: T | null; error: { message: string } | null }, what: string): T {
  if (result.error) throw new Error(`export ${what} failed: ${result.error.message}`);
  return result.data as T;
}

// RLS lets hosts and admins read other people's participants and memberships,
// so every query here filters on the caller explicitly. RLS is not the filter.
export async function buildAccountExport(userId: string): Promise<AccountExport> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  const [profile, priv, participations, guests, memberships, seriesHosts, photos] = await Promise.all([
    supabase
      .from("profiles")
      .select("full_name, avatar_url, email_reminders, role")
      .eq("id", userId)
      .maybeSingle(),
    supabase.from("profiles_private").select("phone, gender").eq("user_id", userId).maybeSingle(),
    supabase
      .from("participants")
      .select(`${PARTICIPANT_FIELDS}, ${SESSION_FIELDS}`)
      .eq("user_id", userId)
      .order("registered_at", { ascending: true }),
    supabase
      .from("participants")
      .select(`${PARTICIPANT_FIELDS}, guest_name, guest_phone, ${SESSION_FIELDS}`)
      .eq("registered_by", userId)
      .is("user_id", null)
      .order("registered_at", { ascending: true }),
    supabase
      .from("memberships")
      .select(
        "id, plan_id, price_idr, quota_total, duration_days, started_at, expires_at, payment_received_at, cancelled_at, created_at, membership_usages(id, participant_id, consumed_at, refunded_at, refund_reason)",
      )
      .eq("user_id", userId)
      .order("created_at", { ascending: true }),
    supabase
      .from("series_hosts")
      .select(
        "user_id, role, added_at, series:session_series(title, weekday, start_time, end_time, location, price, max_participants, status, first_date, ends_on)",
      )
      .eq("user_id", userId)
      .order("added_at", { ascending: true }),
    supabase
      .from("gallery_photos")
      .select("id, gallery_id, storage_path, caption, status, created_at, reviewed_at")
      .eq("uploaded_by", userId)
      .order("created_at", { ascending: true }),
  ]);

  const profileRow = must(profile, "profile");
  const privateRow = must(priv, "private");
  const participantRows = must(participations, "participations") ?? [];

  const participantIds = participantRows.map((p) => (p as { id: string }).id);
  const matchRows = participantIds.length
    ? must(
        await supabase
          .from("match_players")
          .select("match_id, team, matches(session_id, status, started_at, completed_at, created_at)")
          .in("participant_id", participantIds),
        "matches",
      ) ?? []
    : [];

  const level = must(
    await createServiceClient()
      .from("member_levels")
      .select("level, updated_at")
      .eq("user_id", userId)
      .maybeSingle(),
    "skill level",
  );

  return {
    account: {
      email: user?.email ?? null,
      created_at: user?.created_at ?? null,
      last_sign_in_at: user?.last_sign_in_at ?? null,
    },
    profile: profileRow
      ? {
          full_name: profileRow.full_name,
          gender: privateRow?.gender ?? null,
          avatar_url: profileRow.avatar_url,
          email_reminders: profileRow.email_reminders,
          role: profileRow.role,
        }
      : null,
    private: privateRow ? { phone: privateRow.phone } : null,
    skill_level: level,
    participations: participantRows,
    guests_registered: must(guests, "guests") ?? [],
    matches: matchRows,
    memberships: must(memberships, "memberships") ?? [],
    series: (must(seriesHosts, "series") ?? []).map(({ role, added_at, series }) => ({ role, added_at, series })),
    gallery_uploads: (must(photos, "gallery uploads") ?? []).map((p) => ({
      id: p.id,
      gallery_id: p.gallery_id,
      url: galleryPhotoUrl(p.storage_path),
      caption: p.caption,
      status: p.status,
      created_at: p.created_at,
      reviewed_at: p.reviewed_at,
    })),
  };
}

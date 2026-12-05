import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

type Row = Record<string, unknown>;

const ME = "user-me";
const OTHER = "user-other";

let userData: Record<string, Row[]>;
let serviceData: Record<string, Row[]>;
const userTables: string[] = [];
const serviceTables: string[] = [];
const getCurrentUser = vi.fn();

function builder(rows: Row[]) {
  let current = rows;
  const b: Record<string, unknown> = {
    select: () => b,
    eq: (col: string, val: unknown) => {
      current = current.filter((r) => r[col] === val);
      return b;
    },
    is: (col: string, val: unknown) => {
      current = current.filter((r) => r[col] === val);
      return b;
    },
    in: (col: string, vals: unknown[]) => {
      current = current.filter((r) => vals.includes(r[col]));
      return b;
    },
    order: () => b,
    maybeSingle: async () => ({ data: current[0] ?? null, error: null }),
    single: async () => ({ data: current[0] ?? null, error: null }),
    then: (resolve: (v: unknown) => unknown) => resolve({ data: current, error: null }),
  };
  return b;
}

function client(data: () => Record<string, Row[]>, log: string[], withAuth: boolean) {
  return {
    from: (table: string) => {
      log.push(table);
      return builder(data()[table] ?? []);
    },
    ...(withAuth
      ? {
          auth: {
            getUser: async () => ({
              data: {
                user: {
                  id: ME,
                  email: "me@example.com",
                  created_at: "2026-01-01T00:00:00Z",
                  last_sign_in_at: "2026-12-01T00:00:00Z",
                },
              },
            }),
          },
        }
      : {}),
  };
}

vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => client(() => userData, userTables, true),
}));
vi.mock("@/lib/supabase/service", () => ({
  createServiceClient: () => client(() => serviceData, serviceTables, false),
}));
vi.mock("@/lib/dal/user", () => ({
  getCurrentUser: () => getCurrentUser(),
}));

import { buildAccountExport } from "@/lib/dal/account-export";
import { GET } from "@/app/api/me/export/route";

beforeEach(() => {
  userTables.length = 0;
  serviceTables.length = 0;
  getCurrentUser.mockReset();
  userData = {
    profiles: [
      { id: ME, full_name: "Me", avatar_url: null, email_reminders: true, role: "host" },
      { id: OTHER, full_name: "Other", avatar_url: null, email_reminders: false, role: "member" },
    ],
    profiles_private: [
      { user_id: ME, phone: "0811", gender: "male" },
      { user_id: OTHER, phone: "0822", gender: "female" },
    ],
    participants: [
      { id: "p1", user_id: ME, registered_by: ME, status: "confirmed", sessions: { title: "S1" } },
      { id: "p2", user_id: OTHER, registered_by: OTHER, status: "confirmed", sessions: { title: "S1" } },
      { id: "g1", user_id: null, registered_by: ME, guest_name: "Guest A" },
      { id: "g2", user_id: null, registered_by: OTHER, guest_name: "Guest B" },
    ],
    match_players: [
      { match_id: "m1", participant_id: "p1", team: 1, matches: { id: "m1", status: "completed" } },
      { match_id: "m2", participant_id: "p2", team: 2, matches: { id: "m2", status: "completed" } },
    ],
    memberships: [
      { id: "ms1", user_id: ME, membership_usages: [{ id: "u1" }] },
      { id: "ms2", user_id: OTHER, membership_usages: [{ id: "u2" }] },
    ],
    series_hosts: [
      {
        user_id: ME,
        role: "owner",
        added_at: "2026-03-01",
        series: { title: "Tuesday Smash", weekday: 2, status: "active" },
      },
      { user_id: OTHER, role: "owner", added_at: "2026-03-02", series: { title: "Other Series" } },
    ],
    gallery_photos: [
      { id: "ph1", uploaded_by: ME, storage_path: "a/1.webp", status: "approved" },
      { id: "ph2", uploaded_by: OTHER, storage_path: "a/2.webp", status: "approved" },
    ],
  };
  serviceData = {
    member_levels: [
      { user_id: ME, level: "intermediate", updated_at: "2026-02-01" },
      { user_id: OTHER, level: "beginner", updated_at: "2026-02-01" },
    ],
  };
});

afterEach(() => {
  vi.useRealTimers();
});

describe("buildAccountExport", () => {
  it("has exactly the ten top-level keys", async () => {
    const out = await buildAccountExport(ME);
    expect(Object.keys(out).sort()).toEqual(
      [
        "account",
        "gallery_uploads",
        "guests_registered",
        "matches",
        "memberships",
        "participations",
        "private",
        "profile",
        "series",
        "skill_level",
      ].sort(),
    );
  });

  it("returns only the caller's rows even though the mock holds other users' rows", async () => {
    const out = await buildAccountExport(ME);
    expect(out.account).toMatchObject({ email: "me@example.com" });
    expect(out.profile).toMatchObject({ full_name: "Me" });
    expect(out.private).toMatchObject({ phone: "0811" });
    expect(out.participations.map((r) => r.id)).toEqual(["p1"]);
    expect(out.guests_registered.map((r) => r.id)).toEqual(["g1"]);
    expect(out.matches.map((r) => r.match_id)).toEqual(["m1"]);
    expect(out.memberships.map((r) => r.id)).toEqual(["ms1"]);
    expect(out.gallery_uploads.map((r) => r.id)).toEqual(["ph1"]);
    expect(out.series).toHaveLength(1);
    expect(out.series[0]).toMatchObject({
      role: "owner",
      added_at: "2026-03-01",
      series: { title: "Tuesday Smash", weekday: 2, status: "active" },
    });
    expect(JSON.stringify(out)).not.toContain("Other Series");
    expect(JSON.stringify(out)).not.toContain("0822");
    expect(JSON.stringify(out)).not.toContain("Guest B");
  });

  it("reads skill_level through the service client only, filtered to the caller", async () => {
    const out = await buildAccountExport(ME);
    expect(out.skill_level).toMatchObject({ level: "intermediate" });
    expect(JSON.stringify(out.skill_level)).not.toContain("beginner");
    expect(serviceTables).toEqual(["member_levels"]);
    expect(userTables).not.toContain("member_levels");
  });
});

describe("buildAccountExport series", () => {
  it("queries series_hosts joined to session_series filtered by the caller", async () => {
    const out = await buildAccountExport(ME);
    expect(userTables).toContain("series_hosts");
    expect(out.series).toHaveLength(1);
  });

  it("an admin exporting their own account sees only their own series rows", async () => {
    userData.profiles = [{ id: ME, full_name: "Me", avatar_url: null, email_reminders: true, role: "admin" }];
    const out = await buildAccountExport(ME);
    expect(out.series.map((r) => (r.series as { title: string }).title)).toEqual(["Tuesday Smash"]);
  });
});

describe("GET /api/me/export", () => {
  it("returns 401 without data when signed out", async () => {
    getCurrentUser.mockResolvedValue(null);
    const res = await GET();
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({ error: "unauthorized" });
    expect(res.headers.get("Cache-Control")).toBe("private, no-store");
    expect(userTables).toEqual([]);
    expect(serviceTables).toEqual([]);
  });

  it("sends a dated attachment with no-store", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-02T10:00:00Z"));
    getCurrentUser.mockResolvedValue({ id: ME });
    const res = await GET();
    expect(res.status).toBe(200);
    expect(res.headers.get("Content-Disposition")).toBe(
      'attachment; filename="twogether-export-2026-12-02.json"',
    );
    expect(res.headers.get("Cache-Control")).toBe("private, no-store");
    expect(res.headers.get("Content-Type")).toContain("application/json");
    const body = await res.json();
    expect(body.profile.full_name).toBe("Me");
  });
});

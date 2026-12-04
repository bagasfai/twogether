import { beforeEach, describe, expect, it, vi } from "vitest";

const revalidatePath = vi.fn();
const createClient = vi.fn();
const getCurrentUser = vi.fn();

vi.mock("server-only", () => ({}));
vi.mock("next/cache", () => ({ revalidatePath: (...a: unknown[]) => revalidatePath(...a) }));
vi.mock("@/lib/supabase/server", () => ({ createClient: () => createClient() }));
vi.mock("@/lib/dal/user", () => ({ getCurrentUser: () => getCurrentUser() }));

import {
  addSeriesCohost,
  applySeriesTemplate,
  createSeries,
  generateSeriesNow,
  publishSeriesDrafts,
  removeSeriesCohost,
  setSeriesStatus,
  skipSeriesDate,
  stopSeries,
  transferSeriesOwnership,
  unskipSeriesDate,
  updateSeries,
} from "@/lib/actions/series";
import { getSeries, listSeriesOccurrences } from "@/lib/dal/series";
import { publicSessionRevalidationPaths } from "@/lib/sessions/revalidate";
import type { SeriesInput } from "@/lib/validation/series";

const USER_ID = "aaaaaaaa-1111-4111-8111-bbbbbbbbbbbb";
const SERIES_ID = "cccccccc-2222-4222-8222-dddddddddddd";
const OTHER_ID = "eeeeeeee-3333-4333-8333-ffffffffffff";

const OPEN_PLAY: SeriesInput = {
  title: "Weekly Rally",
  description: null,
  location: "GOR Jakbar",
  locationUrl: null,
  price: 50000,
  kind: "open_play",
  premiumSurchargeIdr: 0,
  coachCount: null,
  seatsPerCoach: null,
  courtCount: 3,
  maxParticipants: 24,
  waitlistCapacity: 4,
  startTime: "19:00",
  endTime: "21:00",
  firstDate: "2026-12-10",
  endsOn: null,
};

const DRILLING: SeriesInput = {
  ...OPEN_PLAY,
  kind: "drilling",
  premiumSurchargeIdr: 10000,
  coachCount: 2,
  seatsPerCoach: 6,
  courtCount: 2,
  maxParticipants: 12,
};

const TEMPLATE_COLUMNS = [
  "title",
  "description",
  "start_time",
  "end_time",
  "location",
  "location_url",
  "price",
  "premium_surcharge_idr",
  "coach_count",
  "seats_per_coach",
  "court_count",
  "max_participants",
  "waitlist_capacity",
  "ends_on",
];

type DbResult = { data: unknown; error: { code: string; message: string } | null };

type Opts = {
  tableResult?: DbResult;
  rpcResults?: Record<string, DbResult>;
};

function makeClient(opts: Opts = {}) {
  const chain: string[] = [];
  const builder: Record<string, unknown> = {};
  for (const method of ["insert", "update", "select", "eq", "gte", "order", "limit", "maybeSingle", "single"]) {
    builder[method] = vi.fn((...args: unknown[]) => {
      void args;
      chain.push(method);
      return builder;
    });
  }
  const tableResult = opts.tableResult ?? { data: [{ id: SERIES_ID }], error: null };
  builder.then = (resolve: (v: DbResult) => unknown) => resolve(tableResult);
  const from = vi.fn((table: string) => {
    void table;
    return builder;
  });
  const rpc = vi.fn(async (name: string, args: Record<string, unknown>) => {
    void args;
    return opts.rpcResults?.[name] ?? { data: null, error: null };
  });
  const client = { from, rpc };
  createClient.mockResolvedValue(client);
  return { from, rpc, builder, chain };
}

const jb = (code: string): DbResult => ({ data: null, error: { code, message: code } });

function revalidatedPaths(): unknown[] {
  return revalidatePath.mock.calls.map((call) => call[0]);
}

function expectSeriesRevalidationOnly() {
  const paths = revalidatedPaths();
  expect(paths).toContain("/series");
  expect(paths).toContain(`/series/${SERIES_ID}`);
  for (const { path } of publicSessionRevalidationPaths()) expect(paths).not.toContain(path);
  expect(paths).not.toContain("/dashboard");
}

beforeEach(() => {
  vi.clearAllMocks();
  getCurrentUser.mockResolvedValue({ id: USER_ID, email: "host@x.com", role: "host" });
});

describe("createSeries", () => {
  it("returns not_authenticated without a user", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClient();
    const res = await createSeries(OPEN_PLAY);
    expect(res).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.from).not.toHaveBeenCalled();
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("rejects bad input with field errors before touching Supabase", async () => {
    const m = makeClient();
    const res = await createSeries({ ...OPEN_PLAY, title: "x", endTime: "18:00" });
    expect(res).toMatchObject({ ok: false, code: "validation" });
    if (res.ok) return;
    expect(res.fieldErrors?.title?.length).toBeGreaterThan(0);
    expect(res.fieldErrors?.endTime?.length).toBeGreaterThan(0);
    expect(createClient).not.toHaveBeenCalled();
    expect(m.from).not.toHaveBeenCalled();
  });

  it("inserts with a client id and no select, then generates drafts", async () => {
    const m = makeClient({ rpcResults: { generate_series_now: { data: 4, error: null } } });
    const res = await createSeries(OPEN_PLAY);
    expect(res.ok).toBe(true);
    if (!res.ok) return;

    expect(m.from).toHaveBeenCalledWith("session_series");
    const insertMock = m.builder.insert as ReturnType<typeof vi.fn>;
    const payload = insertMock.mock.calls[0][0] as Record<string, unknown>;
    expect(payload).toEqual({
      id: res.data.id,
      title: "Weekly Rally",
      description: null,
      location: "GOR Jakbar",
      location_url: null,
      first_date: "2026-12-10",
      start_time: "19:00",
      end_time: "21:00",
      ends_on: null,
      price: 50000,
      kind: "open_play",
      premium_surcharge_idr: 0,
      coach_count: null,
      seats_per_coach: null,
      court_count: 3,
      max_participants: 24,
      waitlist_capacity: 4,
      created_by: USER_ID,
    });
    expect(res.data.id).toMatch(/^[0-9a-f-]{36}$/);
    expect(m.chain).toEqual(["insert"]);
    expect(m.rpc).toHaveBeenCalledWith("generate_series_now", { p_series_id: res.data.id });
    expect(revalidatedPaths()).toContain(`/series/${res.data.id}`);
    expect(revalidatedPaths()).toContain("/series");
    for (const { path } of publicSessionRevalidationPaths()) expect(revalidatedPaths()).not.toContain(path);
  });

  it("derives drilling capacity and courts from the coach fields", async () => {
    const m = makeClient();
    const res = await createSeries(DRILLING);
    expect(res.ok).toBe(true);
    const insertMock = m.builder.insert as ReturnType<typeof vi.fn>;
    expect(insertMock.mock.calls[0][0]).toMatchObject({
      kind: "drilling",
      coach_count: 2,
      seats_per_coach: 6,
      court_count: 2,
      max_participants: 12,
      premium_surcharge_idr: 10000,
    });
  });

  it("returns not_authorized on an RLS refusal and does not call the RPC", async () => {
    const m = makeClient({ tableResult: jb("42501") });
    const res = await createSeries(OPEN_PLAY);
    expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("returns unknown on another insert error", async () => {
    const m = makeClient({ tableResult: jb("23514") });
    const res = await createSeries(OPEN_PLAY);
    expect(res).toMatchObject({ ok: false, code: "unknown" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("still returns the id when generation fails after the insert", async () => {
    const m = makeClient({ rpcResults: { generate_series_now: jb("JB033") } });
    const res = await createSeries(OPEN_PLAY);
    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(m.rpc).toHaveBeenCalledWith("generate_series_now", { p_series_id: res.data.id });
  });
});

describe("updateSeries", () => {
  it("returns not_authenticated without a user", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClient();
    expect(await updateSeries(SERIES_ID, OPEN_PLAY)).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.from).not.toHaveBeenCalled();
  });

  it("rejects a bad id or bad input before touching Supabase", async () => {
    makeClient();
    const badId = await updateSeries("nope", OPEN_PLAY);
    expect(badId).toMatchObject({ ok: false, code: "validation" });
    if (!badId.ok) expect(badId.fieldErrors?.id?.length).toBeGreaterThan(0);
    const badInput = await updateSeries(SERIES_ID, { ...OPEN_PLAY, startTime: "7pm" });
    expect(badInput).toMatchObject({ ok: false, code: "validation" });
    if (!badInput.ok) expect(badInput.fieldErrors?.startTime?.length).toBeGreaterThan(0);
    expect(createClient).not.toHaveBeenCalled();
  });

  it("sends only the template columns", async () => {
    const m = makeClient();
    const res = await updateSeries(SERIES_ID, OPEN_PLAY);
    expect(res).toEqual({ ok: true, data: null });
    expect(m.from).toHaveBeenCalledWith("session_series");
    const updateMock = m.builder.update as ReturnType<typeof vi.fn>;
    const payload = updateMock.mock.calls[0][0] as Record<string, unknown>;
    expect(Object.keys(payload).sort()).toEqual([...TEMPLATE_COLUMNS].sort());
    expect(payload).toMatchObject({ start_time: "19:00", end_time: "21:00", court_count: 3, max_participants: 24 });
    expect(m.builder.eq).toHaveBeenCalledWith("id", SERIES_ID);
    expectSeriesRevalidationOnly();
  });

  it("derives capacity for a drilling series", async () => {
    const m = makeClient();
    await updateSeries(SERIES_ID, DRILLING);
    const updateMock = m.builder.update as ReturnType<typeof vi.fn>;
    expect(updateMock.mock.calls[0][0]).toMatchObject({
      coach_count: 2,
      seats_per_coach: 6,
      court_count: 2,
      max_participants: 12,
    });
  });

  it("maps 42501 to not_authorized", async () => {
    makeClient({ tableResult: jb("42501") });
    expect(await updateSeries(SERIES_ID, OPEN_PLAY)).toMatchObject({ ok: false, code: "not_authorized" });
    expect(revalidatePath).not.toHaveBeenCalled();
  });

  it("returns not_authorized when no row was updated", async () => {
    makeClient({ tableResult: { data: [], error: null } });
    expect(await updateSeries(SERIES_ID, OPEN_PLAY)).toMatchObject({ ok: false, code: "not_authorized" });
  });
});

type RpcCase = {
  name: string;
  call: () => Promise<{ ok: boolean }>;
  badCall: () => Promise<{ ok: boolean }>;
  rpc: string;
  params: Record<string, unknown>;
  data: unknown;
  expected: unknown;
};

const rpcCases: RpcCase[] = [
  {
    name: "setSeriesStatus",
    call: () => setSeriesStatus(SERIES_ID, "paused"),
    badCall: () => setSeriesStatus(SERIES_ID, "stopped" as "paused"),
    rpc: "set_series_status",
    params: { p_series_id: SERIES_ID, p_status: "paused" },
    data: null,
    expected: null,
  },
  {
    name: "stopSeries",
    call: () => stopSeries(SERIES_ID),
    badCall: () => stopSeries("nope"),
    rpc: "stop_series",
    params: { p_series_id: SERIES_ID },
    data: [{ deleted: 3, kept: 1 }],
    expected: { deleted: 3, kept: 1 },
  },
  {
    name: "generateSeriesNow",
    call: () => generateSeriesNow(SERIES_ID),
    badCall: () => generateSeriesNow("nope"),
    rpc: "generate_series_now",
    params: { p_series_id: SERIES_ID },
    data: 2,
    expected: { created: 2 },
  },
  {
    name: "skipSeriesDate",
    call: () => skipSeriesDate(SERIES_ID, "2026-12-17"),
    badCall: () => skipSeriesDate(SERIES_ID, "17/12/2026"),
    rpc: "skip_series_date",
    params: { p_series_id: SERIES_ID, p_date: "2026-12-17" },
    data: null,
    expected: null,
  },
  {
    name: "applySeriesTemplate",
    call: () => applySeriesTemplate(SERIES_ID),
    badCall: () => applySeriesTemplate("nope"),
    rpc: "apply_series_template",
    params: { p_series_id: SERIES_ID },
    data: [{ updated: 4, skipped: 1 }],
    expected: { updated: 4, skipped: 1 },
  },
  {
    name: "addSeriesCohost",
    call: () => addSeriesCohost(SERIES_ID, OTHER_ID),
    badCall: () => addSeriesCohost(SERIES_ID, "nope"),
    rpc: "add_series_cohost",
    params: { p_series_id: SERIES_ID, p_user_id: OTHER_ID },
    data: null,
    expected: null,
  },
  {
    name: "removeSeriesCohost",
    call: () => removeSeriesCohost(SERIES_ID, OTHER_ID),
    badCall: () => removeSeriesCohost("nope", OTHER_ID),
    rpc: "remove_series_cohost",
    params: { p_series_id: SERIES_ID, p_user_id: OTHER_ID },
    data: null,
    expected: null,
  },
  {
    name: "transferSeriesOwnership",
    call: () => transferSeriesOwnership(SERIES_ID, OTHER_ID),
    badCall: () => transferSeriesOwnership(SERIES_ID, "nope"),
    rpc: "transfer_series_ownership",
    params: { p_series_id: SERIES_ID, p_new_owner: OTHER_ID },
    data: null,
    expected: null,
  },
];

describe.each(rpcCases)("$name", ({ call, badCall, rpc, params, data, expected }) => {
  it("returns not_authenticated without a user", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClient();
    expect(await call()).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("rejects bad input with field errors before touching Supabase", async () => {
    const m = makeClient();
    const res = (await badCall()) as { ok: boolean; code?: string; fieldErrors?: Record<string, string[]> };
    expect(res).toMatchObject({ ok: false, code: "validation" });
    expect(Object.keys(res.fieldErrors ?? {}).length).toBeGreaterThan(0);
    expect(createClient).not.toHaveBeenCalled();
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("calls the RPC with the exact params and revalidates series pages only", async () => {
    const m = makeClient({ rpcResults: { [rpc]: { data, error: null } } });
    expect(await call()).toEqual({ ok: true, data: expected });
    expect(m.rpc).toHaveBeenCalledTimes(1);
    expect(m.rpc).toHaveBeenCalledWith(rpc, params);
    expectSeriesRevalidationOnly();
  });

  it("maps an RPC error through failFromRpc", async () => {
    makeClient({ rpcResults: { [rpc]: jb("JB034") } });
    expect(await call()).toMatchObject({ ok: false, code: "invalid_state" });
    expect(revalidatePath).not.toHaveBeenCalled();
  });
});

describe("unskipSeriesDate", () => {
  it("returns not_authenticated without a user", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClient();
    expect(await unskipSeriesDate(SERIES_ID, "2026-12-17")).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("rejects a bad date before touching Supabase", async () => {
    const m = makeClient();
    const res = await unskipSeriesDate(SERIES_ID, "tomorrow");
    expect(res).toMatchObject({ ok: false, code: "validation" });
    if (!res.ok) expect(res.fieldErrors?.date?.length).toBeGreaterThan(0);
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("unskips then regenerates", async () => {
    const m = makeClient({ rpcResults: { generate_series_now: { data: 1, error: null } } });
    expect(await unskipSeriesDate(SERIES_ID, "2026-12-17")).toEqual({ ok: true, data: null });
    expect(m.rpc.mock.calls).toEqual([
      ["unskip_series_date", { p_series_id: SERIES_ID, p_date: "2026-12-17" }],
      ["generate_series_now", { p_series_id: SERIES_ID }],
    ]);
    expectSeriesRevalidationOnly();
  });

  it("does not regenerate when the unskip fails", async () => {
    const m = makeClient({ rpcResults: { unskip_series_date: jb("JB007") } });
    expect(await unskipSeriesDate(SERIES_ID, "2026-12-17")).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.rpc).toHaveBeenCalledTimes(1);
  });

  it("still succeeds when regeneration fails after the unskip", async () => {
    makeClient({ rpcResults: { generate_series_now: jb("JB033") } });
    expect(await unskipSeriesDate(SERIES_ID, "2026-12-17")).toEqual({ ok: true, data: null });
  });
});

describe("publishSeriesDrafts", () => {
  it("returns not_authenticated without a user", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClient();
    expect(await publishSeriesDrafts(SERIES_ID, null)).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("rejects a bad through date before touching Supabase", async () => {
    const m = makeClient();
    const res = await publishSeriesDrafts(SERIES_ID, "soon");
    expect(res).toMatchObject({ ok: false, code: "validation" });
    if (!res.ok) expect(res.fieldErrors?.through?.length).toBeGreaterThan(0);
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("publishes everything when through is null", async () => {
    const m = makeClient({ rpcResults: { publish_series_drafts: { data: [{ published: 3, skipped: 1 }], error: null } } });
    expect(await publishSeriesDrafts(SERIES_ID, null)).toEqual({ ok: true, data: { published: 3, skipped: 1 } });
    expect(m.rpc).toHaveBeenCalledWith("publish_series_drafts", { p_series_id: SERIES_ID });
  });

  it("passes the through date and revalidates public pages", async () => {
    const m = makeClient({ rpcResults: { publish_series_drafts: { data: [{ published: 1, skipped: 0 }], error: null } } });
    expect(await publishSeriesDrafts(SERIES_ID, "2026-12-24")).toEqual({ ok: true, data: { published: 1, skipped: 0 } });
    expect(m.rpc).toHaveBeenCalledWith("publish_series_drafts", { p_series_id: SERIES_ID, p_through: "2026-12-24" });
    expect(revalidatePath).toHaveBeenCalledWith("/dashboard");
    expect(revalidatePath).toHaveBeenCalledWith(`/series/${SERIES_ID}`);
    for (const { path, type } of publicSessionRevalidationPaths()) {
      expect(revalidatePath).toHaveBeenCalledWith(path, type);
    }
  });

  it("maps an RPC error through failFromRpc", async () => {
    makeClient({ rpcResults: { publish_series_drafts: jb("JB033") } });
    expect(await publishSeriesDrafts(SERIES_ID, null)).toMatchObject({ ok: false, code: "invalid_state" });
    expect(revalidatePath).not.toHaveBeenCalled();
  });
});

describe("series DAL", () => {
  it("normalizes database times to HH:mm", async () => {
    makeClient({
      tableResult: {
        data: {
          id: SERIES_ID,
          title: "Weekly Rally",
          description: null,
          location: "GOR Jakbar",
          location_url: null,
          first_date: "2026-12-10",
          weekday: 4,
          start_time: "19:00:00",
          end_time: "21:30:00",
          ends_on: null,
          price: 50000,
          kind: "open_play",
          premium_surcharge_idr: 0,
          coach_count: null,
          seats_per_coach: null,
          court_count: 3,
          max_participants: 24,
          waitlist_capacity: 4,
          status: "active",
          created_by: USER_ID,
          last_error: null,
          last_error_at: null,
          stopped_at: null,
        },
        error: null,
      },
    });
    const series = await getSeries(SERIES_ID);
    expect(series).toMatchObject({ startTime: "19:00", endTime: "21:30", firstDate: "2026-12-10" });
  });

  it("merges sessions and skips into one sorted occurrence list", async () => {
    makeClient({
      tableResult: {
        data: {
          sessions: [
            { id: "s2", status: "draft", occurrence_date: "2026-12-24" },
            { id: "s1", status: "scheduled", occurrence_date: "2026-12-10" },
          ],
          series_skips: [{ occurrence_date: "2026-12-17" }],
        },
        error: null,
      },
    });
    expect(await listSeriesOccurrences(SERIES_ID)).toEqual([
      { date: "2026-12-10", sessionId: "s1", status: "scheduled", skipped: false },
      { date: "2026-12-17", sessionId: null, status: null, skipped: true },
      { date: "2026-12-24", sessionId: "s2", status: "draft", skipped: false },
    ]);
  });
});

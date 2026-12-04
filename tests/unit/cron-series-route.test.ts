import { readFileSync } from "node:fs";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const rpc = vi.fn();
const drainEmailOutbox = vi.fn();

vi.mock("@/lib/supabase/service", () => ({
  createServiceClient: () => ({ rpc }),
}));
vi.mock("@/lib/email/drain-outbox", () => ({
  drainEmailOutbox: (...args: unknown[]) => drainEmailOutbox(...args),
}));

import { GET, maxDuration } from "@/app/api/cron/series/route";
import { isProtected } from "@/proxy";

function request(authorization?: string) {
  return new Request("http://localhost/api/cron/series", {
    headers: authorization === undefined ? {} : { authorization },
  });
}

beforeEach(() => {
  rpc.mockReset();
  drainEmailOutbox.mockReset();
  rpc.mockResolvedValue({ data: [{ series: 4, created: 7, failed: 1 }], error: null });
  vi.stubEnv("CRON_SECRET", "s3cret");
  vi.spyOn(console, "error").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});

describe("cron series route", () => {
  it("allows up to 300 seconds", () => {
    expect(maxDuration).toBe(300);
  });

  it("rejects a missing header", async () => {
    const res = await GET(request());
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({ error: "unauthorized" });
    expect(rpc).not.toHaveBeenCalled();
  });

  it("rejects a wrong secret", async () => {
    const res = await GET(request("Bearer nope"));
    expect(res.status).toBe(401);
    expect(rpc).not.toHaveBeenCalled();
  });

  it("rejects a bearer of a different length without throwing", async () => {
    const res = await GET(request("Bearer s3cret-and-much-longer"));
    expect(res.status).toBe(401);
    expect(rpc).not.toHaveBeenCalled();
  });

  it("rejects when CRON_SECRET is unset", async () => {
    vi.stubEnv("CRON_SECRET", "");
    for (const header of ["Bearer ", "Bearer undefined", "Bearer", undefined]) {
      const res = await GET(request(header));
      expect(res.status).toBe(401);
    }
    delete process.env.CRON_SECRET;
    for (const header of ["Bearer ", "Bearer undefined"]) {
      const res = await GET(request(header));
      expect(res.status).toBe(401);
    }
    expect(rpc).not.toHaveBeenCalled();
  });

  it("generates series and returns the row", async () => {
    const res = await GET(request("Bearer s3cret"));
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ series: 4, created: 7, failed: 1 });
    expect(rpc).toHaveBeenCalledTimes(1);
    expect(rpc).toHaveBeenCalledWith("generate_all_series");
    expect(drainEmailOutbox).not.toHaveBeenCalled();
  });

  it("accepts a single-object result", async () => {
    rpc.mockResolvedValue({ data: { series: 1, created: 2, failed: 0 }, error: null });
    const res = await GET(request("Bearer s3cret"));
    expect(await res.json()).toEqual({ series: 1, created: 2, failed: 0 });
  });

  it("returns zeros when the RPC returns no rows", async () => {
    for (const data of [[], null]) {
      rpc.mockResolvedValue({ data, error: null });
      const res = await GET(request("Bearer s3cret"));
      expect(res.status).toBe(200);
      expect(await res.json()).toEqual({ series: 0, created: 0, failed: 0 });
    }
  });

  it("returns 500 and logs when the RPC errors", async () => {
    rpc.mockResolvedValue({ data: null, error: { message: "boom" } });
    const res = await GET(request("Bearer s3cret"));
    expect(res.status).toBe(500);
    expect(await res.json()).toEqual({ error: "generation_failed" });
    expect(console.error).toHaveBeenCalled();
    expect(drainEmailOutbox).not.toHaveBeenCalled();
  });

  it("returns 500 and logs when the RPC throws", async () => {
    rpc.mockRejectedValue(new Error("network"));
    const res = await GET(request("Bearer s3cret"));
    expect(res.status).toBe(500);
    expect(await res.json()).toEqual({ error: "generation_failed" });
    expect(console.error).toHaveBeenCalled();
  });

  it("is outside the protected routes", () => {
    expect(isProtected("/api/cron/series")).toBe(false);
  });

  it("declares the daily schedule", () => {
    const config = JSON.parse(readFileSync("vercel.json", "utf8"));
    expect(config.crons).toContainEqual({ path: "/api/cron/series", schedule: "30 11 * * *" });
    expect(config.git).toEqual({ deploymentEnabled: { main: true, "**": false } });
  });
});

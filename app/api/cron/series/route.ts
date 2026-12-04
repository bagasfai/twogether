import { timingSafeEqual } from "node:crypto";
import { createServiceClient } from "@/lib/supabase/service";

export const maxDuration = 300;

type GenerationRow = { series: number; created: number; failed: number };

function isAuthorized(request: Request): boolean {
  const secret = process.env.CRON_SECRET;
  if (!secret) return false;
  const expected = Buffer.from(`Bearer ${secret}`);
  const received = Buffer.from(request.headers.get("authorization") ?? "");
  return expected.length === received.length && timingSafeEqual(expected, received);
}

export async function GET(request: Request): Promise<Response> {
  if (!isAuthorized(request)) {
    return Response.json({ error: "unauthorized" }, { status: 401 });
  }

  try {
    const { data, error } = await createServiceClient().rpc("generate_all_series");
    if (error) {
      console.error("series cron: generate_all_series failed", error.message);
      return Response.json({ error: "generation_failed" }, { status: 500 });
    }
    const row = (Array.isArray(data) ? data[0] : data) as GenerationRow | null | undefined;
    return Response.json({
      series: row?.series ?? 0,
      created: row?.created ?? 0,
      failed: row?.failed ?? 0,
    });
  } catch (error) {
    console.error("series cron: generate_all_series threw", error);
    return Response.json({ error: "generation_failed" }, { status: 500 });
  }
}

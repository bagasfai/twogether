"use server";

import { z } from "zod";
import { revalidatePath } from "next/cache";
import { publicSessionRevalidationPaths } from "@/lib/sessions/revalidate";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/dal/user";
import { fail, failFromRpc, failFromZod, ok, type ActionResult } from "@/lib/actions/result";
import {
  seriesCohostSchema,
  seriesDateSchema,
  seriesIdSchema,
  seriesPublishSchema,
  seriesSchema,
  type SeriesInput,
} from "@/lib/validation/series";

const seriesStatusSchema = seriesIdSchema.extend({ status: z.enum(["active", "paused"]) });

function templateColumns(values: SeriesInput) {
  const isDrilling = values.kind === "drilling";
  return {
    title: values.title,
    description: values.description,
    start_time: values.startTime,
    end_time: values.endTime,
    location: values.location,
    location_url: values.locationUrl,
    price: values.price,
    premium_surcharge_idr: values.premiumSurchargeIdr,
    coach_count: isDrilling ? values.coachCount : null,
    seats_per_coach: isDrilling ? values.seatsPerCoach : null,
    court_count: isDrilling ? (values.coachCount ?? values.courtCount) : values.courtCount,
    max_participants: isDrilling
      ? (values.coachCount ?? 0) * (values.seatsPerCoach ?? 0)
      : values.maxParticipants,
    waitlist_capacity: values.waitlistCapacity,
    ends_on: values.endsOn,
  };
}

function revalidateSeries(id: string) {
  revalidatePath("/series");
  revalidatePath(`/series/${id}`);
}

function firstRow<T>(data: T[] | null): T | undefined {
  return data?.[0];
}

export async function createSeries(input: SeriesInput): Promise<ActionResult<{ id: string }>> {
  const parsed = seriesSchema.safeParse(input);
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const values = parsed.data;
  const id = crypto.randomUUID();
  const supabase = await createClient();

  const { error } = await supabase.from("session_series").insert({
    id,
    ...templateColumns(values),
    first_date: values.firstDate,
    kind: values.kind,
    created_by: user.id,
  });

  if (error) {
    if (error.code === "42501") return fail("not_authorized");
    return fail("unknown", "Could not create the series.");
  }

  const { error: generateError } = await supabase.rpc("generate_series_now", { p_series_id: id });
  if (generateError) console.error("[series] generate after create failed", generateError.code, generateError.message);

  revalidateSeries(id);
  return ok({ id });
}

export async function updateSeries(id: string, input: SeriesInput): Promise<ActionResult<null>> {
  const idParsed = seriesIdSchema.safeParse({ id });
  if (!idParsed.success) return failFromZod(idParsed.error);

  const parsed = seriesSchema.safeParse(input);
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("session_series")
    .update(templateColumns(parsed.data))
    .eq("id", idParsed.data.id)
    .select("id");

  if (error) {
    if (error.code === "42501") return fail("not_authorized");
    return fail("unknown", "Could not update the series.");
  }
  if (!data || data.length === 0) return fail("not_authorized");

  revalidateSeries(idParsed.data.id);
  return ok(null);
}

export async function setSeriesStatus(id: string, status: "active" | "paused"): Promise<ActionResult<null>> {
  const parsed = seriesStatusSchema.safeParse({ id, status });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("set_series_status", {
    p_series_id: parsed.data.id,
    p_status: parsed.data.status,
  });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

export async function stopSeries(id: string): Promise<ActionResult<{ deleted: number; kept: number }>> {
  const parsed = seriesIdSchema.safeParse({ id });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("stop_series", { p_series_id: parsed.data.id });
  if (error) return failFromRpc(error);

  const row = firstRow(data);
  revalidateSeries(parsed.data.id);
  return ok({ deleted: row?.deleted ?? 0, kept: row?.kept ?? 0 });
}

export async function generateSeriesNow(id: string): Promise<ActionResult<{ created: number }>> {
  const parsed = seriesIdSchema.safeParse({ id });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("generate_series_now", { p_series_id: parsed.data.id });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok({ created: data ?? 0 });
}

export async function publishSeriesDrafts(
  id: string,
  through: string | null,
): Promise<ActionResult<{ published: number; skipped: number }>> {
  const parsed = seriesPublishSchema.safeParse({ id, through });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("publish_series_drafts", {
    p_series_id: parsed.data.id,
    ...(parsed.data.through ? { p_through: parsed.data.through } : {}),
  });
  if (error) return failFromRpc(error);

  const row = firstRow(data);
  revalidatePath("/dashboard");
  revalidatePath("/series");
  revalidatePath(`/series/${parsed.data.id}`);
  for (const { path, type } of publicSessionRevalidationPaths()) revalidatePath(path, type);
  return ok({ published: row?.published ?? 0, skipped: row?.skipped ?? 0 });
}

export async function skipSeriesDate(id: string, date: string): Promise<ActionResult<null>> {
  const parsed = seriesDateSchema.safeParse({ id, date });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("skip_series_date", {
    p_series_id: parsed.data.id,
    p_date: parsed.data.date,
  });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

export async function unskipSeriesDate(id: string, date: string): Promise<ActionResult<null>> {
  const parsed = seriesDateSchema.safeParse({ id, date });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("unskip_series_date", {
    p_series_id: parsed.data.id,
    p_date: parsed.data.date,
  });
  if (error) return failFromRpc(error);

  const { error: generateError } = await supabase.rpc("generate_series_now", { p_series_id: parsed.data.id });
  if (generateError) console.error("[series] generate after unskip failed", generateError.code, generateError.message);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

export async function applySeriesTemplate(id: string): Promise<ActionResult<{ updated: number; skipped: number }>> {
  const parsed = seriesIdSchema.safeParse({ id });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("apply_series_template", { p_series_id: parsed.data.id });
  if (error) return failFromRpc(error);

  const row = firstRow(data);
  revalidateSeries(parsed.data.id);
  return ok({ updated: row?.updated ?? 0, skipped: row?.skipped ?? 0 });
}

export async function addSeriesCohost(id: string, userId: string): Promise<ActionResult<null>> {
  const parsed = seriesCohostSchema.safeParse({ id, userId });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("add_series_cohost", {
    p_series_id: parsed.data.id,
    p_user_id: parsed.data.userId,
  });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

export async function removeSeriesCohost(id: string, userId: string): Promise<ActionResult<null>> {
  const parsed = seriesCohostSchema.safeParse({ id, userId });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("remove_series_cohost", {
    p_series_id: parsed.data.id,
    p_user_id: parsed.data.userId,
  });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

export async function transferSeriesOwnership(id: string, newOwnerId: string): Promise<ActionResult<null>> {
  const parsed = seriesCohostSchema.safeParse({ id, userId: newOwnerId });
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  const supabase = await createClient();
  const { error } = await supabase.rpc("transfer_series_ownership", {
    p_series_id: parsed.data.id,
    p_new_owner: parsed.data.userId,
  });
  if (error) return failFromRpc(error);

  revalidateSeries(parsed.data.id);
  return ok(null);
}

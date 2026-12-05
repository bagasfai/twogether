import type { z } from "zod";
import type { SeriesDetail, SeriesOccurrence } from "@/lib/dal/series";
import type { seriesSchema } from "@/lib/validation/series";

export type SeriesFormValues = z.input<typeof seriesSchema>;

const WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];

export function weekdayLabel(isoWeekday: number | null): string {
  if (isoWeekday === null || isoWeekday < 1 || isoWeekday > 7) return "—";
  return WEEKDAYS[isoWeekday - 1];
}

export function seriesFormValues(series: SeriesDetail): SeriesFormValues {
  return {
    title: series.title,
    description: series.description ?? "",
    location: series.location,
    locationUrl: series.locationUrl ?? "",
    price: series.price !== null ? String(series.price) : "",
    kind: series.kind,
    premiumSurchargeIdr: String(series.premiumSurchargeIdr),
    coachCount: series.coachCount !== null ? String(series.coachCount) : null,
    seatsPerCoach: series.seatsPerCoach !== null ? String(series.seatsPerCoach) : null,
    courtCount: String(series.courtCount),
    maxParticipants: String(series.maxParticipants),
    waitlistCapacity: String(series.waitlistCapacity),
    startTime: series.startTime,
    endTime: series.endTime,
    firstDate: series.firstDate,
    endsOn: series.endsOn ?? "",
  };
}

export type OccurrenceAction = "skip" | "unskip" | "cancel_from_session" | "none";

export function occurrenceAction(occurrence: SeriesOccurrence): OccurrenceAction {
  if (occurrence.skipped) return "unskip";
  if (occurrence.status === "draft") return "skip";
  if (occurrence.status === "scheduled" || occurrence.status === "live") return "cancel_from_session";
  return "none";
}

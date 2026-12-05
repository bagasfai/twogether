import { z } from "zod";
import {
  applyDrillingRules,
  courtCountField,
  kindField,
  locationField,
  maxParticipantsField,
  optionalCount,
  optionalPrice,
  optionalText,
  optionalUrl,
  premiumSurchargeField,
  titleField,
  waitlistCapacityField,
} from "./session-fields";

const wallClockTime = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, "Use HH:mm");

export const seriesBase = z.object({
  title: titleField,
  description: optionalText,
  location: locationField,
  locationUrl: optionalUrl,
  price: optionalPrice,
  kind: kindField,
  premiumSurchargeIdr: premiumSurchargeField,
  coachCount: optionalCount(20).default(null),
  seatsPerCoach: optionalCount(10).default(null),
  courtCount: courtCountField,
  maxParticipants: maxParticipantsField,
  waitlistCapacity: waitlistCapacityField,
  startTime: wallClockTime,
  endTime: wallClockTime,
  firstDate: z.iso.date("Pick the first date"),
  endsOn: z.preprocess(
    (value) => (value === "" || value === null || value === undefined ? null : value),
    z.iso.date("Pick a valid end date").nullable(),
  ),
});

export const seriesSchema = seriesBase
  .refine((value) => value.endTime > value.startTime, {
    message: "End time must be after the start time",
    path: ["endTime"],
  })
  .refine((value) => value.endsOn === null || value.endsOn >= value.firstDate, {
    message: "End date cannot be before the first date",
    path: ["endsOn"],
  })
  .superRefine(applyDrillingRules);

export type SeriesInput = z.infer<typeof seriesSchema>;

export const seriesIdSchema = z.object({ id: z.uuid() });

export const seriesDateSchema = z.object({ id: z.uuid(), date: z.iso.date() });

export const seriesCohostSchema = z.object({ id: z.uuid(), userId: z.uuid() });

export const seriesPublishSchema = z.object({ id: z.uuid(), through: z.iso.date().nullable() });

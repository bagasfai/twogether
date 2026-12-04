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

export const sessionSchema = z
  .object({
    title: titleField,
    description: optionalText,
    // datetime-local values, e.g. "2026-10-02T19:00" — no timezone suffix
    startsAt: z.string().min(1, "Pick a start time"),
    endsAt: z.string().min(1, "Pick an end time"),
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
    registrationState: z.enum(["closed", "open"]),
    // a host creates drafts and scheduled sessions; live/completed/cancelled are
    // lifecycle transitions, not things you pick in a create form
    status: z.enum(["draft", "scheduled"]),
  })
  // mirrors the sessions_time_order CHECK so the form catches it before the DB does
  .refine((value) => new Date(value.endsAt) > new Date(value.startsAt), {
    message: "End time must be after the start time",
    path: ["endsAt"],
  })
  .superRefine(applyDrillingRules);

export type SessionInput = z.infer<typeof sessionSchema>;

export const sessionIdSchema = z.object({ id: z.uuid() });

// A datetime-local input has no zone designator, so a bare value like
// "2026-10-02T19:00" is ambiguous once it reaches a Server Action: Date
// parsing there happens in the SERVER process's zone (TZ=UTC on Vercel), not
// the browser's. The client is responsible for converting to a zoned instant
// (a "Z" suffix or a "+HH:MM"/"-HH:MM" offset) before it ever reaches the
// action; this predicate lets the action refuse anything that skipped that
// step instead of silently mis-storing it. Exported (rather than inlined in
// the action) purely so it is unit-testable as plain logic.
const ZONED_INSTANT = /([Zz]|[+-]\d{2}:\d{2})$/;

export function isZonedInstant(value: string): boolean {
  return ZONED_INSTANT.test(value);
}

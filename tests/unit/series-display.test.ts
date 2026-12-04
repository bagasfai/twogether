import { describe, expect, it } from "vitest";
import { occurrenceAction, seriesFormValues, weekdayLabel } from "@/lib/series/display";
import type { SeriesDetail } from "@/lib/dal/series";

const base: SeriesDetail = {
  id: "11111111-1111-4111-8111-111111111111",
  title: "Thursday Open Play",
  description: null,
  location: "GOR Jakarta Barat",
  locationUrl: null,
  price: null,
  kind: "open_play",
  premiumSurchargeIdr: 0,
  coachCount: null,
  seatsPerCoach: null,
  courtCount: 4,
  maxParticipants: 16,
  waitlistCapacity: 4,
  startTime: "19:00",
  endTime: "22:00",
  firstDate: "2026-12-10",
  endsOn: null,
  weekday: 4,
  status: "active",
  createdBy: null,
  lastError: null,
  lastErrorAt: null,
  stoppedAt: null,
};

describe("weekdayLabel", () => {
  it("maps ISO weekdays to names", () => {
    expect(weekdayLabel(1)).toBe("Monday");
    expect(weekdayLabel(7)).toBe("Sunday");
  });

  it("returns a dash for a missing or out-of-range weekday", () => {
    expect(weekdayLabel(null)).toBe("—");
    expect(weekdayLabel(0)).toBe("—");
  });
});

describe("seriesFormValues", () => {
  it("turns nullable fields into blank strings and numbers into strings", () => {
    expect(seriesFormValues(base)).toEqual({
      title: "Thursday Open Play",
      description: "",
      location: "GOR Jakarta Barat",
      locationUrl: "",
      price: "",
      kind: "open_play",
      premiumSurchargeIdr: "0",
      coachCount: null,
      seatsPerCoach: null,
      courtCount: "4",
      maxParticipants: "16",
      waitlistCapacity: "4",
      startTime: "19:00",
      endTime: "22:00",
      firstDate: "2026-12-10",
      endsOn: "",
    });
  });

  it("keeps drilling coach fields and set values", () => {
    const values = seriesFormValues({
      ...base,
      kind: "drilling",
      coachCount: 2,
      seatsPerCoach: 6,
      courtCount: 2,
      maxParticipants: 12,
      price: 50000,
      premiumSurchargeIdr: 25000,
      endsOn: "2027-03-01",
      description: "Coached",
      locationUrl: "https://maps.example.com",
    });
    expect(values).toMatchObject({
      kind: "drilling",
      coachCount: "2",
      seatsPerCoach: "6",
      courtCount: "2",
      maxParticipants: "12",
      price: "50000",
      premiumSurchargeIdr: "25000",
      endsOn: "2027-03-01",
      description: "Coached",
      locationUrl: "https://maps.example.com",
    });
  });
});

describe("occurrenceAction", () => {
  const sessionId = "22222222-2222-4222-8222-222222222222";

  it("offers unskip for a skipped date", () => {
    expect(occurrenceAction({ date: "2026-12-10", sessionId: null, status: null, skipped: true })).toBe("unskip");
  });

  it("offers skip for a draft week", () => {
    expect(occurrenceAction({ date: "2026-12-10", sessionId, status: "draft", skipped: false })).toBe("skip");
  });

  it("points published weeks to the session page", () => {
    expect(occurrenceAction({ date: "2026-12-10", sessionId, status: "scheduled", skipped: false })).toBe(
      "cancel_from_session",
    );
    expect(occurrenceAction({ date: "2026-12-10", sessionId, status: "live", skipped: false })).toBe(
      "cancel_from_session",
    );
  });

  it("offers nothing for finished or cancelled weeks", () => {
    expect(occurrenceAction({ date: "2026-12-10", sessionId, status: "completed", skipped: false })).toBe("none");
    expect(occurrenceAction({ date: "2026-12-10", sessionId, status: "cancelled", skipped: false })).toBe("none");
  });
});

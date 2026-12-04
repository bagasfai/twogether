import { describe, expect, it } from "vitest";
import { sessionSchema } from "@/lib/validation/session";
import {
  seriesBase,
  seriesCohostSchema,
  seriesDateSchema,
  seriesIdSchema,
  seriesPublishSchema,
  seriesSchema,
} from "@/lib/validation/series";

const UUID = "3f1d2c4b-5a6e-4f70-8a9b-0c1d2e3f4a5b";
const UUID2 = "7a8b9c0d-1e2f-4a3b-9c4d-5e6f7a8b9c0d";

const openPlay = {
  title: "Open Play Rabu",
  description: "",
  location: "GOR Jakarta Barat",
  locationUrl: "",
  price: "50000",
  courtCount: "3",
  maxParticipants: "18",
  waitlistCapacity: "4",
  startTime: "19:00",
  endTime: "21:00",
  firstDate: "2026-12-09",
  endsOn: "",
};

const drilling = {
  ...openPlay,
  kind: "drilling",
  premiumSurchargeIdr: "20000",
  coachCount: "2",
  seatsPerCoach: "4",
  courtCount: "2",
  maxParticipants: "8",
};

function issuePaths(input: unknown) {
  const result = seriesSchema.safeParse(input);
  return result.success ? [] : result.error.issues.map((issue) => issue.path.join("."));
}

function issueAt(input: unknown, path: string) {
  const result = seriesSchema.safeParse(input);
  if (result.success) return undefined;
  return result.error.issues.find((issue) => issue.path.join(".") === path)?.message;
}

describe("seriesSchema", () => {
  it("parses a valid open play series", () => {
    const result = seriesSchema.safeParse(openPlay);
    expect(result.success).toBe(true);
    if (!result.success) return;
    expect(result.data).toMatchObject({
      title: "Open Play Rabu",
      description: null,
      locationUrl: null,
      price: 50000,
      kind: "open_play",
      premiumSurchargeIdr: 0,
      coachCount: null,
      seatsPerCoach: null,
      courtCount: 3,
      maxParticipants: 18,
      waitlistCapacity: 4,
      startTime: "19:00",
      endTime: "21:00",
      firstDate: "2026-12-09",
      endsOn: null,
    });
  });

  it.each(["8:00", "24:00", "08:00:00"])("rejects startTime %s", (startTime) => {
    expect(issuePaths({ ...openPlay, startTime, endTime: "23:59" })).toContain("startTime");
  });

  it.each(["8:00", "24:00", "08:00:00"])("rejects endTime %s", (endTime) => {
    expect(issuePaths({ ...openPlay, startTime: "00:00", endTime })).toContain("endTime");
  });

  it("rejects an end time equal to the start time on endTime", () => {
    expect(issuePaths({ ...openPlay, startTime: "08:00", endTime: "08:00" })).toEqual(["endTime"]);
  });

  it("rejects an end time before the start time on endTime", () => {
    expect(issuePaths({ ...openPlay, startTime: "20:00", endTime: "19:30" })).toEqual(["endTime"]);
  });

  it("rejects an invalid firstDate", () => {
    expect(issuePaths({ ...openPlay, firstDate: "2026-02-30" })).toContain("firstDate");
    expect(issuePaths({ ...openPlay, firstDate: "" })).toContain("firstDate");
  });

  it("rejects endsOn earlier than firstDate on endsOn", () => {
    expect(issuePaths({ ...openPlay, endsOn: "2026-12-08" })).toEqual(["endsOn"]);
  });

  it("accepts endsOn equal to firstDate", () => {
    const result = seriesSchema.safeParse({ ...openPlay, endsOn: "2026-12-09" });
    expect(result.success).toBe(true);
    if (result.success) expect(result.data.endsOn).toBe("2026-12-09");
  });

  it("turns a blank endsOn into null", () => {
    const result = seriesSchema.safeParse({ ...openPlay, endsOn: "" });
    expect(result.success).toBe(true);
    if (result.success) expect(result.data.endsOn).toBeNull();
  });

  it("is idempotent: parsing the output again succeeds with the same value", () => {
    for (const input of [openPlay, drilling, { ...openPlay, endsOn: "2027-03-31" }]) {
      const once = seriesSchema.parse(input);
      const twice = seriesSchema.safeParse(once);
      expect(twice.success).toBe(true);
      if (twice.success) expect(twice.data).toEqual(once);
    }
  });

  it("parses a valid drilling series", () => {
    const result = seriesSchema.safeParse(drilling);
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data).toMatchObject({
        kind: "drilling",
        coachCount: 2,
        seatsPerCoach: 4,
        courtCount: 2,
        maxParticipants: 8,
        premiumSurchargeIdr: 20000,
      });
    }
  });

  it("requires drilling maxParticipants to equal coachCount * seatsPerCoach", () => {
    expect(issueAt({ ...drilling, maxParticipants: "9" }, "maxParticipants")).toBe(
      "Must equal coaches x seats per coach",
    );
  });

  it("requires drilling courtCount to equal coachCount", () => {
    expect(issueAt({ ...drilling, courtCount: "3" }, "courtCount")).toBe("Drilling uses one court per coach");
  });

  it("requires coach fields on drilling", () => {
    const input = { ...drilling, coachCount: "", seatsPerCoach: "" };
    expect(issueAt(input, "coachCount")).toBe("How many coaches?");
    expect(issueAt(input, "seatsPerCoach")).toBe("How many seats per coach?");
  });

  it("rejects open play with a surcharge", () => {
    expect(issueAt({ ...openPlay, premiumSurchargeIdr: "10000" }, "premiumSurchargeIdr")).toBe(
      "Surcharge only applies to drilling sessions",
    );
  });

  it("rejects open play with coach fields", () => {
    expect(issueAt({ ...openPlay, coachCount: "1" }, "kind")).toBe("Coach fields only apply to drilling sessions");
  });

  it("uses the same drilling messages as sessionSchema", () => {
    const sessionDrilling = {
      ...drilling,
      startsAt: "2026-12-09T19:00",
      endsAt: "2026-12-09T21:00",
      registrationState: "open",
      status: "scheduled",
      maxParticipants: "9",
      courtCount: "3",
    };
    const session = sessionSchema.safeParse(sessionDrilling);
    const series = seriesSchema.safeParse({ ...drilling, maxParticipants: "9", courtCount: "3" });
    expect(session.success).toBe(false);
    expect(series.success).toBe(false);
    if (session.success || series.success) return;
    const pick = (issues: { path: PropertyKey[]; message: string }[]) =>
      issues.map((issue) => [issue.path.join("."), issue.message]);
    expect(pick(series.error.issues)).toEqual(pick(session.error.issues));
  });

  it("has no session-only keys", () => {
    const keys = Object.keys(seriesBase.shape);
    for (const key of ["status", "registrationState", "startsAt", "endsAt"]) {
      expect(keys).not.toContain(key);
    }
    expect(keys).toEqual(
      expect.arrayContaining(["startTime", "endTime", "firstDate", "endsOn", "kind", "coachCount", "seatsPerCoach"]),
    );
  });

  it("drops session-only keys from the output", () => {
    const result = seriesSchema.safeParse({ ...openPlay, status: "scheduled", startsAt: "2026-12-09T19:00" });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data).not.toHaveProperty("status");
      expect(result.data).not.toHaveProperty("startsAt");
    }
  });
});

describe("series id schemas", () => {
  it("seriesIdSchema needs a uuid", () => {
    expect(seriesIdSchema.safeParse({ id: UUID }).success).toBe(true);
    expect(seriesIdSchema.safeParse({ id: "nope" }).success).toBe(false);
  });

  it("seriesDateSchema needs a uuid and an ISO date", () => {
    expect(seriesDateSchema.safeParse({ id: UUID, date: "2026-12-16" }).success).toBe(true);
    expect(seriesDateSchema.safeParse({ id: UUID, date: "16/12/2026" }).success).toBe(false);
    expect(seriesDateSchema.safeParse({ id: "nope", date: "2026-12-16" }).success).toBe(false);
  });

  it("seriesCohostSchema needs two uuids", () => {
    expect(seriesCohostSchema.safeParse({ id: UUID, userId: UUID2 }).success).toBe(true);
    expect(seriesCohostSchema.safeParse({ id: UUID, userId: "nope" }).success).toBe(false);
  });

  it("seriesPublishSchema accepts an ISO date or null for through", () => {
    expect(seriesPublishSchema.safeParse({ id: UUID, through: "2026-12-31" }).success).toBe(true);
    expect(seriesPublishSchema.safeParse({ id: UUID, through: null }).success).toBe(true);
    expect(seriesPublishSchema.safeParse({ id: UUID, through: "soon" }).success).toBe(false);
    expect(seriesPublishSchema.safeParse({ id: UUID }).success).toBe(false);
  });
});

const sessionOpen = {
  title: "Open Play Rabu",
  description: "",
  startsAt: "2026-10-07T19:00",
  endsAt: "2026-10-07T21:00",
  location: "GOR Jakarta Barat",
  locationUrl: "",
  price: "50000",
  courtCount: "3",
  maxParticipants: "18",
  waitlistCapacity: "4",
  registrationState: "open",
  status: "scheduled",
};

const sessionDrilling = {
  ...sessionOpen,
  kind: "drilling",
  premiumSurchargeIdr: "20000",
  coachCount: "2",
  seatsPerCoach: "4",
  courtCount: "2",
  maxParticipants: "8",
};

const parityCases: [string, unknown, { success: boolean; paths: string[] }][] = [
  ["valid open play", sessionOpen, { success: true, paths: [] }],
  ["valid drilling", sessionDrilling, { success: true, paths: [] }],
  ["end before start", { ...sessionOpen, endsAt: "2026-10-07T18:00" }, { success: false, paths: ["endsAt"] }],
  [
    "short title and bad url",
    { ...sessionOpen, title: "ab", locationUrl: "not a url" },
    { success: false, paths: ["title", "locationUrl"] },
  ],
  [
    "drilling capacity and court mismatch",
    { ...sessionDrilling, maxParticipants: "9", courtCount: "3" },
    { success: false, paths: ["maxParticipants", "courtCount"] },
  ],
  [
    "open play with surcharge and coach",
    { ...sessionOpen, premiumSurchargeIdr: "10000", coachCount: "1" },
    { success: false, paths: ["kind", "premiumSurchargeIdr"] },
  ],
];

describe("sessionSchema parity after extraction", () => {
  it.each(parityCases)("%s", (_name, input, expected) => {
    const result = sessionSchema.safeParse(input);
    expect({
      success: result.success,
      paths: result.success ? [] : result.error.issues.map((issue) => issue.path.join(".")),
    }).toEqual(expected);
  });
});

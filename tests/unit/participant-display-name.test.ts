import { describe, expect, it } from "vitest";
import { isFormerMember, participantDisplayName } from "@/lib/participants/display-name";

describe("participantDisplayName", () => {
  it("uses the full name for a member", () => {
    expect(participantDisplayName({ fullName: "Ana", guestName: null, anonymizedAt: null })).toBe("Ana");
  });

  it("uses the guest name for a guest", () => {
    expect(participantDisplayName({ fullName: null, guestName: "Budi", anonymizedAt: null })).toBe("Budi");
  });

  it("labels an anonymized row as a former member", () => {
    expect(
      participantDisplayName({ fullName: null, guestName: null, anonymizedAt: "2026-12-01T00:00:00Z" }),
    ).toBe("Former member");
  });

  it("falls back to Unnamed player for a member without a name", () => {
    expect(participantDisplayName({ fullName: null, guestName: null, anonymizedAt: null })).toBe("Unnamed player");
  });
});

describe("isFormerMember", () => {
  it("is true only when anonymizedAt is set", () => {
    expect(isFormerMember({ anonymizedAt: "2026-12-01T00:00:00Z" })).toBe(true);
    expect(isFormerMember({ anonymizedAt: null })).toBe(false);
  });
});

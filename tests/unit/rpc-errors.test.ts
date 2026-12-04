import { describe, expect, it } from "vitest";
import { z } from "zod";
import { mapRpcError, messageForCode } from "@/lib/errors/rpc";
import { failFromRpc, failFromZod, ok } from "@/lib/actions/result";

describe("mapRpcError", () => {
  const cases = [
    ["JB001", "registration_closed"],
    ["JB002", "session_full"],
    ["JB003", "registration_conflict"],
    ["JB004", "not_authenticated"],
    ["JB005", "invalid_match_player"],
    ["JB006", "wrong_isolation"],
    ["JB007", "not_authorized"],
    ["JB008", "not_found"],
    ["JB009", "court_not_available"],
    ["JB010", "court_has_active_match"],
    ["JB012", "upload_not_eligible"],
    ["JB013", "upload_window_closed"],
    ["JB014", "upload_cap_reached"],
    ["JB015", "invalid_upload"],
    ["JB016", "invalid_state"],
    ["JB017", "player_busy"],
    ["JB018", "not_found"],
    ["JB019", "invalid_state"],
    ["JB020", "invalid_state"],
    ["JB021", "invalid_state"],
    ["JB022", "invalid_state"],
    ["JB023", "invalid_state"],
    ["JB024", "invalid_state"],
    ["JB025", "invalid_state"],
    ["JB026", "invalid_state"],
    ["JB027", "player_in_match"],
    ["JB028", "account_owns_sessions"],
    ["JB029", "account_last_admin"],
    ["JB030", "account_in_live_session"],
    ["JB031", "account_deletion_retry"],
    ["JB032", "account_owns_series"],
    ["JB033", "invalid_state"],
    ["JB034", "invalid_state"],
    ["JB035", "invalid_state"],
    ["JB036", "validation"],
  ] as const;

  it.each(cases)("maps %s to %s", (pgCode, appCode) => {
    expect(mapRpcError({ code: pgCode, message: "anything at all" }).code).toBe(appCode);
  });

  it("gives every mapped code a non-empty user-facing message", () => {
    for (const [pgCode] of cases) {
      expect(mapRpcError({ code: pgCode }).message.length).toBeGreaterThan(0);
    }
  });

  it("maps JB020-JB026 to invalid_state with a non-empty message", () => {
    for (let n = 20; n <= 26; n++) {
      const mapped = mapRpcError({ code: `JB0${n}`, message: "internal wording" });
      expect(mapped.code).toBe("invalid_state");
      expect(messageForCode(mapped.code).length).toBeGreaterThan(0);
      expect(mapped.message).toBe(messageForCode("invalid_state"));
    }
  });

  it("explains a blocked hand-over without telling a member to cancel a match", () => {
    expect(mapRpcError({ code: "JB027" }).message).toBe(
      "This player is in an active match. The seat can be handed over once the match ends or is cancelled.",
    );
  });

  it("gives the account deletion codes their exact messages", () => {
    expect(mapRpcError({ code: "JB028" }).message).toBe(
      "You own upcoming sessions. Hand them over or cancel them before deleting your account.",
    );
    expect(mapRpcError({ code: "JB029" }).message).toBe(
      "You are the only admin. Make someone else an admin before deleting this account.",
    );
    expect(mapRpcError({ code: "JB030" }).message).toBe(
      "You are in a live session. Delete your account after it ends.",
    );
    expect(mapRpcError({ code: "JB031" }).message).toBe(
      "Your account changed while it was being deleted. Try again.",
    );
  });

  it("tells a series owner to stop or transfer the series", () => {
    expect(mapRpcError({ code: "JB032" }).message).toBe(
      "You own a recurring series. Stop it or transfer it to a co-host before deleting your account.",
    );
  });

  it("maps JB033-JB035 to invalid_state and JB036 to validation with their messages", () => {
    for (const pgCode of ["JB033", "JB034", "JB035"]) {
      expect(mapRpcError({ code: pgCode, message: "internal wording" })).toMatchObject({
        code: "invalid_state",
        message: messageForCode("invalid_state"),
      });
    }
    expect(mapRpcError({ code: "JB036" })).toMatchObject({
      code: "validation",
      message: messageForCode("validation"),
    });
  });

  it("does not leak the raw database message for an internal failure", () => {
    const mapped = mapRpcError({ code: "JB006", message: "requires read committed isolation" });
    expect(mapped.message).not.toContain("isolation");
  });

  it("falls back to unknown for an unrecognised code", () => {
    expect(mapRpcError({ code: "23505", message: "duplicate key" }).code).toBe("unknown");
  });

  it("falls back to unknown for a null error", () => {
    expect(mapRpcError(null).code).toBe("unknown");
  });

  it("ignores the message entirely when deciding the code", () => {
    // a reworded database message must not change the outcome
    expect(mapRpcError({ code: "JB002", message: "no room left" }).code).toBe("session_full");
  });
});

describe("ActionResult", () => {
  it("wraps a success", () => {
    expect(ok({ id: "abc" })).toEqual({ ok: true, data: { id: "abc" } });
  });

  it("turns an rpc error into a failure carrying the mapped code", () => {
    const result = failFromRpc({ code: "JB007", message: "not authorized" });
    expect(result.ok).toBe(false);
    expect(result.code).toBe("not_authorized");
  });

  it("turns a zod error into field errors keyed by path", () => {
    const schema = z.object({ email: z.email(), name: z.string().min(2) });
    const parsed = schema.safeParse({ email: "nope", name: "x" });
    expect(parsed.success).toBe(false);
    if (parsed.success) return;

    const result = failFromZod(parsed.error);
    expect(result.code).toBe("validation");
    expect(result.fieldErrors?.email?.length).toBeGreaterThan(0);
    expect(result.fieldErrors?.name?.length).toBeGreaterThan(0);
  });

  it("files a top-level zod issue under _form", () => {
    const schema = z
      .object({ a: z.number(), b: z.number() })
      .refine((v) => v.b > v.a, { message: "b must exceed a" });
    const parsed = schema.safeParse({ a: 2, b: 1 });
    if (parsed.success) throw new Error("expected a failure");

    expect(failFromZod(parsed.error).fieldErrors?._form?.[0]).toBe("b must exceed a");
  });
});

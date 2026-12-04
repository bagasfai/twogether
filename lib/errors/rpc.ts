// The JB codes are raised by the SECURITY DEFINER registration RPCs. Map off
// error.code only -- never error.message. The messages are internal wording and
// have already been reworded once; the codes are the contract.
//
//   JB001 registration is not open
//   JB002 session is full
//   JB003 already registered, or nothing to cancel
//   JB004 not authenticated
//   JB005 invalid match player
//   JB006 wrong transaction isolation
//   JB007 not authorized
//   JB008 session, participant or gallery photo not found
//   JB009 court not available for a new/starting match
//   JB010 court has an active match, cannot delete
//   JB011 guest registration missing a required field
//   JB012 not eligible to add photos to this gallery
//   JB013 photo upload window for the session has closed
//   JB014 pending-photo cap reached
//   JB015 invalid upload path or missing/foreign uploaded object
//   JB016 stale or invalid state: photo not pending, unknown review action,
//         or session not scheduled (start_session)
//   JB017 participant is already in a scheduled or in-progress match
//   JB018 membership or plan not found or inactive (admin membership RPCs;
//         also a grant to a missing user)
//   JB019 membership already cancelled
//   JB020 session kind cannot change once participant rows exist
//   JB021 replacement already has a seat on the session, or a cancelled row
//         with a live quota usage (transfer_participation)
//   JB022 seat is not confirmed (transfer_participation)
//   JB023 transfer not allowed now: member after starts_at, or session not
//         scheduled or live (transfer_participation)
//   JB024 new capacity is below the confirmed count (adjust_session_capacity)
//   JB025 a court that would be removed is not idle (adjust_session_capacity)
//   JB026 session is not drilling, or not draft, scheduled or live
//         (adjust_session_capacity)
//   JB027 seat holder is in a scheduled or in-progress match (transfer_participation)
//   JB028 account owns a draft, scheduled or live session (delete_account)
//   JB029 account is the last admin (delete_account)
//   JB030 account has an active registration in a live session (delete_account)
//   JB031 account gained an upcoming registration while it was being deleted
//         (delete_account); retry
//   JB032 account owns a series that is not stopped (delete_account)
//   JB033 series is stopped, or not active for generation
//   JB034 series date is published or has participants; cancel the session
//         instead (skip_series_date)
//   JB035 series owner cannot be removed, or the new owner is not a different
//         co-host (remove_series_cohost, transfer_series_ownership)
//   JB036 series co-host or new owner does not hold the host or admin role

export const RPC_CODE_MAP = {
  JB001: "registration_closed",
  JB002: "session_full",
  JB003: "registration_conflict",
  JB004: "not_authenticated",
  JB005: "invalid_match_player",
  JB006: "wrong_isolation",
  JB007: "not_authorized",
  JB008: "not_found",
  JB009: "court_not_available",
  JB010: "court_has_active_match",
  JB011: "validation",
  JB012: "upload_not_eligible",
  JB013: "upload_window_closed",
  JB014: "upload_cap_reached",
  JB015: "invalid_upload",
  JB016: "invalid_state",
  JB017: "player_busy",
  JB018: "not_found",
  JB019: "invalid_state",
  JB020: "invalid_state",
  JB021: "invalid_state",
  JB022: "invalid_state",
  JB023: "invalid_state",
  JB024: "invalid_state",
  JB025: "invalid_state",
  JB026: "invalid_state",
  JB027: "player_in_match",
  JB028: "account_owns_sessions",
  JB029: "account_last_admin",
  JB030: "account_in_live_session",
  JB031: "account_deletion_retry",
  JB032: "account_owns_series",
  JB033: "invalid_state",
  JB034: "invalid_state",
  JB035: "invalid_state",
  JB036: "validation",
} as const;

export type RpcErrorCode = Exclude<(typeof RPC_CODE_MAP)[keyof typeof RPC_CODE_MAP], "validation">;
export type AppErrorCode = RpcErrorCode | "validation" | "rate_limited" | "unknown";

const MESSAGES: Record<AppErrorCode, string> = {
  registration_closed: "Registration for this session is not open.",
  session_full: "This session is full.",
  // JB003 is still overloaded between "already registered" and "nothing to
  // cancel". Both mean the caller acted on a stale view, so one message covers
  // them; splitting the code would buy copy, not behaviour.
  registration_conflict: "Your registration changed. Reload the page and try again.",
  not_authenticated: "Please log in to continue.",
  invalid_match_player: "That player cannot be added to this match.",
  // JB006 means the RPC ran under the wrong transaction isolation. That is a
  // programming error, never the user's doing, so it gets a generic message and
  // the detail goes to the log.
  wrong_isolation: "Something went wrong on our side. Please try again.",
  not_authorized: "You do not have permission to do that.",
  not_found: "We could not find that.",
  court_not_available: "That court isn't available right now.",
  court_has_active_match: "Cancel or complete the match on this court before deleting it.",
  upload_not_eligible: "You can't add photos to this album.",
  upload_window_closed: "The window for adding photos to this session has closed.",
  upload_cap_reached: "You have 20 photos waiting for approval. Wait for a host to review them.",
  invalid_upload: "That photo could not be added. Please try again.",
  invalid_state: "This has already changed. Reload and try again.",
  player_busy: "A player in this match is already in another active match.",
  player_in_match:
    "This player is in an active match. The seat can be handed over once the match ends or is cancelled.",
  account_owns_sessions:
    "You own upcoming sessions. Hand them over or cancel them before deleting your account.",
  account_last_admin:
    "You are the only admin. Make someone else an admin before deleting this account.",
  account_in_live_session: "You are in a live session. Delete your account after it ends.",
  account_deletion_retry: "Your account changed while it was being deleted. Try again.",
  account_owns_series:
    "You own a recurring series. Stop it or transfer it to a co-host before deleting your account.",
  validation: "Please check the highlighted fields.",
  rate_limited: "Too many requests. Please try again later.",
  unknown: "Something went wrong. Please try again.",
};

export type MappedRpcError = {
  code: AppErrorCode;
  message: string;
  /** Raw database message, for server-side logging only. Never render this. */
  detail?: string;
};

export function mapRpcError(
  error: { code?: string | null; message?: string } | null | undefined,
): MappedRpcError {
  const pgCode = error?.code ?? "";
  const code: AppErrorCode =
    pgCode in RPC_CODE_MAP ? RPC_CODE_MAP[pgCode as keyof typeof RPC_CODE_MAP] : "unknown";

  return { code, message: MESSAGES[code], detail: error?.message };
}

export function messageForCode(code: AppErrorCode): string {
  return MESSAGES[code];
}

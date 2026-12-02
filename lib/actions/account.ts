"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { createServiceClient } from "@/lib/supabase/service";
import { getCurrentUser } from "@/lib/dal/user";
import { fail, failFromRpc, failFromZod, ok, type ActionResult } from "@/lib/actions/result";
import {
  adminDeleteMemberSchema,
  memberIdSchema,
  deleteAccountSchema,
  emailsMatch,
  type AdminDeleteMemberInput,
  type DeleteAccountInput,
} from "@/lib/validation/account";

type UserClient = Awaited<ReturnType<typeof createClient>>;

const AVATAR_BUCKET = "avatars";
const RETRY_CODE = "JB031";
const MAX_ATTEMPTS = 3;

const EMAIL_MISMATCH = { confirmEmail: ["The email does not match this account"] };
const FORFEIT_REQUIRED = { acknowledgeForfeit: ["Confirm that the active membership will be forfeited"] };

// Queued memberships (not started, no expiry yet) count: the RPC forfeits
// every uncancelled row, so the confirmation has to cover them too.
async function hasActiveMembership(supabase: UserClient, userId: string): Promise<boolean> {
  const { data, error } = await supabase
    .from("memberships")
    .select("id")
    .eq("user_id", userId)
    .is("cancelled_at", null)
    .or(`expires_at.is.null,expires_at.gt.${new Date().toISOString()}`)
    .limit(1);
  if (error) throw error;
  return (data ?? []).length > 0;
}

// JB031: a registration landed while the RPC ran and it rolled back entirely,
// so another attempt starts from a clean state.
async function runDeleteAccountRpc(
  supabase: UserClient,
  userId: string,
): Promise<ActionResult<string[]>> {
  for (let attempt = 1; ; attempt++) {
    const { data, error } = await supabase.rpc("delete_account", { p_user_id: userId });
    if (!error) return ok(data ?? []);
    if (error.code !== RETRY_CODE || attempt >= MAX_ATTEMPTS) return failFromRpc(error);
  }
}

// Not exported: every export of a "use server" file is a callable endpoint.
// Runs straight after the RPC commits; a retry of the whole action is safe
// because the RPC is idempotent and returns the same object names.
async function finishAccountDeletion(userId: string, avatarPaths: string[]): Promise<void> {
  const service = createServiceClient();

  if (avatarPaths.length > 0) {
    const { error: removeError } = await service.storage.from(AVATAR_BUCKET).remove(avatarPaths);
    if (removeError) throw removeError;
  }

  const { error: deleteError } = await service.auth.admin.deleteUser(userId);
  if (deleteError) throw deleteError;
}

async function finishOrFail(userId: string, avatarPaths: string[]): Promise<ActionResult<null>> {
  try {
    await finishAccountDeletion(userId, avatarPaths);
  } catch (error) {
    console.error("[delete-account] finish failed", error);
    return fail("unknown", "The account could not be fully deleted. Please try again.");
  }
  return ok(null);
}

async function loadTargetEmail(memberId: string): Promise<ActionResult<{ email: string | null }>> {
  const { data, error } = await createServiceClient().auth.admin.getUserById(memberId);
  if (error && error.status !== 404) return fail("unknown");
  if (!data.user) return fail("not_found");
  return ok({ email: data.user.email ?? null });
}

export async function deleteAccount(input: DeleteAccountInput): Promise<ActionResult<null>> {
  const parsed = deleteAccountSchema.safeParse(input);
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");

  if (!user.email || !emailsMatch(parsed.data.confirmEmail, user.email)) {
    return fail("validation", undefined, EMAIL_MISMATCH);
  }

  const supabase = await createClient();

  try {
    if (!parsed.data.acknowledgeForfeit && (await hasActiveMembership(supabase, user.id))) {
      return fail("validation", undefined, FORFEIT_REQUIRED);
    }
  } catch {
    return fail("unknown");
  }

  const rpc = await runDeleteAccountRpc(supabase, user.id);
  if (!rpc.ok) return rpc;

  const finished = await finishOrFail(user.id, rpc.data);
  if (!finished.ok) return finished;

  await supabase.auth.signOut();
  redirect("/?account=deleted");
}

export async function adminDeleteMember(input: AdminDeleteMemberInput): Promise<ActionResult<null>> {
  const parsed = adminDeleteMemberSchema.safeParse(input);
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");
  if (user.role !== "admin") return fail("not_authorized");
  if (parsed.data.memberId === user.id) return fail("not_authorized");

  const { memberId } = parsed.data;

  const target = await loadTargetEmail(memberId);
  if (!target.ok) return target;

  if (!target.data.email || !emailsMatch(parsed.data.confirmEmail, target.data.email)) {
    return fail("validation", undefined, EMAIL_MISMATCH);
  }

  const supabase = await createClient();

  // memberships_select lets an admin read any member's rows.
  try {
    if (!parsed.data.acknowledgeForfeit && (await hasActiveMembership(supabase, memberId))) {
      return fail("validation", undefined, FORFEIT_REQUIRED);
    }
  } catch {
    return fail("unknown");
  }

  const rpc = await runDeleteAccountRpc(supabase, memberId);
  if (!rpc.ok) return rpc;

  const finished = await finishOrFail(memberId, rpc.data);
  if (!finished.ok) return finished;

  revalidatePath("/admin");
  return ok(null);
}

export async function getMemberEmailForDeletion(input: { memberId: string }): Promise<ActionResult<{ email: string }>> {
  const parsed = memberIdSchema.safeParse(input);
  if (!parsed.success) return failFromZod(parsed.error);

  const user = await getCurrentUser();
  if (!user) return fail("not_authenticated");
  if (user.role !== "admin") return fail("not_authorized");
  if (parsed.data.memberId === user.id) return fail("not_authorized");

  const target = await loadTargetEmail(parsed.data.memberId);
  if (!target.ok) return target;
  if (!target.data.email) return fail("not_found");
  return ok({ email: target.data.email });
}

import { beforeEach, describe, expect, it, vi } from "vitest";

const revalidatePath = vi.fn();
const createClient = vi.fn();
const createServiceClient = vi.fn();
const getCurrentUser = vi.fn();
const redirect = vi.fn((url: string) => {
  throw new Error(`NEXT_REDIRECT:${url}`);
});

vi.mock("server-only", () => ({}));
vi.mock("next/cache", () => ({ revalidatePath: (...a: unknown[]) => revalidatePath(...a) }));
vi.mock("next/navigation", () => ({ redirect: (url: string) => redirect(url) }));
vi.mock("@/lib/supabase/server", () => ({ createClient: () => createClient() }));
vi.mock("@/lib/supabase/service", () => ({ createServiceClient: () => createServiceClient() }));
vi.mock("@/lib/dal/user", () => ({ getCurrentUser: () => getCurrentUser() }));

import { adminDeleteMember, deleteAccount, getMemberEmailForDeletion } from "@/lib/actions/account";
import { emailsMatch } from "@/lib/validation/account";

const USER_ID = "aaaaaaaa-1111-4111-8111-bbbbbbbbbbbb";
const MEMBER_ID = "cccccccc-2222-4222-8222-dddddddddddd";
const PATHS = [`${USER_ID}/avatar.webp`];

type RpcResult = { data: string[] | null; error: { code: string; message: string } | null };

type Opts = {
  activeMemberships?: { id: string }[];
  rpcResults?: RpcResult[];
  removeError?: { message: string } | null;
  deleteUserThrows?: boolean;
  deleteUserError?: { message: string } | null;
  targetEmail?: string | null;
};

function makeClients(opts: Opts = {}) {
  const calls: string[] = [];
  const rpcQueue = [...(opts.rpcResults ?? [{ data: PATHS, error: null }])];

  const membershipResult = { data: opts.activeMemberships ?? [], error: null };
  const query: Record<string, unknown> = {};
  for (const method of ["select", "eq", "is", "or", "limit"]) {
    query[method] = vi.fn(() => query);
  }
  query.then = (resolve: (v: typeof membershipResult) => unknown) => resolve(membershipResult);
  const from = vi.fn((table: string) => {
    void table;
    return query;
  });

  const rpc = vi.fn(async (name: string, args: Record<string, unknown>) => {
    void name;
    void args;
    calls.push("rpc");
    return rpcQueue.length > 1 ? rpcQueue.shift()! : rpcQueue[0];
  });
  const signOut = vi.fn(async () => {
    calls.push("signOut");
    return { error: null };
  });

  const remove = vi.fn(async (paths: string[]) => {
    void paths;
    calls.push("remove");
    return { error: opts.removeError ?? null };
  });
  const storageFrom = vi.fn((bucket: string) => {
    void bucket;
    return { remove };
  });
  const deleteUser = vi.fn(async (id: string) => {
    void id;
    calls.push("deleteUser");
    if (opts.deleteUserThrows) throw new Error("auth down");
    return { data: {}, error: opts.deleteUserError ?? null };
  });
  const getUserById = vi.fn(async (id: string) => {
    void id;
    if (opts.targetEmail === null) {
      return { data: { user: null }, error: { status: 404, message: "User not found" } };
    }
    return { data: { user: { id: MEMBER_ID, email: opts.targetEmail ?? "member@x.com" } }, error: null };
  });

  const user = { from, rpc, auth: { signOut } };
  const service = { storage: { from: storageFrom }, auth: { admin: { deleteUser, getUserById } } };
  createClient.mockResolvedValue(user);
  createServiceClient.mockReturnValue(service);

  return { calls, from, query, rpc, signOut, remove, storageFrom, deleteUser, getUserById };
}

const jb = (code: string): RpcResult => ({ data: null, error: { code, message: code } });

beforeEach(() => {
  vi.clearAllMocks();
  getCurrentUser.mockResolvedValue({ id: USER_ID, email: "me@x.com", role: "member" });
});

describe("emailsMatch", () => {
  it("ignores case and surrounding spaces", () => {
    expect(emailsMatch(" A@B.com ", "a@b.com")).toBe(true);
  });

  it("rejects a different email", () => {
    expect(emailsMatch("a@b.co", "a@b.com")).toBe(false);
  });
});

describe("deleteAccount", () => {
  it("rejects a mismatched email without calling the RPC", async () => {
    const m = makeClients();
    const res = await deleteAccount({ confirmEmail: "other@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "validation" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("requires acknowledgeForfeit when the user has an active membership", async () => {
    const m = makeClients({ activeMemberships: [{ id: "m1" }] });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "validation" });
    expect(m.from).toHaveBeenCalledWith("memberships");
    expect(m.query.eq).toHaveBeenCalledWith("user_id", USER_ID);
    expect(m.query.is).toHaveBeenCalledWith("cancelled_at", null);
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("maps JB028 and does not touch Storage or auth", async () => {
    const m = makeClients({ rpcResults: [jb("JB028")] });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "account_owns_sessions" });
    expect(m.remove).not.toHaveBeenCalled();
    expect(m.deleteUser).not.toHaveBeenCalled();
    expect(m.signOut).not.toHaveBeenCalled();
  });

  it("removes avatars, deletes the user, signs out and redirects, in that order", async () => {
    const m = makeClients({ activeMemberships: [{ id: "m1" }] });
    await expect(deleteAccount({ confirmEmail: " ME@x.com ", acknowledgeForfeit: true })).rejects.toThrow(
      "NEXT_REDIRECT:/?account=deleted",
    );
    expect(m.rpc).toHaveBeenCalledWith("delete_account", { p_user_id: USER_ID });
    expect(m.storageFrom).toHaveBeenCalledWith("avatars");
    expect(m.remove).toHaveBeenCalledWith(PATHS);
    expect(m.deleteUser).toHaveBeenCalledWith(USER_ID);
    expect(m.calls).toEqual(["rpc", "remove", "deleteUser", "signOut"]);
    expect(redirect).toHaveBeenCalledWith("/?account=deleted");
  });

  it("skips Storage when there are no avatar objects", async () => {
    const m = makeClients({ rpcResults: [{ data: [], error: null }] });
    await expect(deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false })).rejects.toThrow(
      "NEXT_REDIRECT",
    );
    expect(m.remove).not.toHaveBeenCalled();
    expect(m.deleteUser).toHaveBeenCalledWith(USER_ID);
  });

  it("returns unknown when deleteUser throws, and a second call finishes the delete", async () => {
    const first = makeClients({ deleteUserThrows: true });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "unknown" });
    expect(first.signOut).not.toHaveBeenCalled();
    expect(redirect).not.toHaveBeenCalled();

    const second = makeClients();
    await expect(deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false })).rejects.toThrow(
      "NEXT_REDIRECT:/?account=deleted",
    );
    expect(second.remove).toHaveBeenCalledWith(PATHS);
    expect(second.deleteUser).toHaveBeenCalledWith(USER_ID);
  });

  it("returns unknown when deleteUser returns an error", async () => {
    const m = makeClients({ deleteUserError: { message: "boom" } });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "unknown" });
    expect(m.signOut).not.toHaveBeenCalled();
  });

  it("retries the RPC on JB031 and succeeds on the third attempt", async () => {
    const m = makeClients({ rpcResults: [jb("JB031"), jb("JB031"), { data: PATHS, error: null }] });
    await expect(deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false })).rejects.toThrow(
      "NEXT_REDIRECT:/?account=deleted",
    );
    expect(m.rpc).toHaveBeenCalledTimes(3);
    expect(m.deleteUser).toHaveBeenCalledWith(USER_ID);
  });

  it("maps JB032 to account_owns_series with the series message and does not retry", async () => {
    const m = makeClients({ rpcResults: [jb("JB032")] });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toEqual({
      ok: false,
      code: "account_owns_series",
      message: "You own a recurring series. Stop it or transfer it to a co-host before deleting your account.",
    });
    expect(m.rpc).toHaveBeenCalledTimes(1);
    expect(m.remove).not.toHaveBeenCalled();
    expect(m.deleteUser).not.toHaveBeenCalled();
  });

  it("gives up after three JB031 failures", async () => {
    const m = makeClients({ rpcResults: [jb("JB031")] });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "account_deletion_retry" });
    expect(m.rpc).toHaveBeenCalledTimes(3);
    expect(m.remove).not.toHaveBeenCalled();
    expect(m.deleteUser).not.toHaveBeenCalled();
  });

  it("does not retry other RPC errors", async () => {
    const m = makeClients({ rpcResults: [jb("JB030")] });
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "account_in_live_session" });
    expect(m.rpc).toHaveBeenCalledTimes(1);
  });

  it("fails when unauthenticated", async () => {
    getCurrentUser.mockResolvedValue(null);
    const m = makeClients();
    const res = await deleteAccount({ confirmEmail: "me@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "not_authenticated" });
    expect(m.rpc).not.toHaveBeenCalled();
  });
});

describe("adminDeleteMember", () => {
  beforeEach(() => {
    getCurrentUser.mockResolvedValue({ id: USER_ID, email: "admin@x.com", role: "admin" });
  });

  it("refuses the admin's own id without calling the RPC", async () => {
    const m = makeClients();
    const res = await adminDeleteMember({ memberId: USER_ID, confirmEmail: "admin@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.rpc).not.toHaveBeenCalled();
    expect(m.deleteUser).not.toHaveBeenCalled();
  });

  it("refuses the admin's own id in uppercase without calling the RPC", async () => {
    const m = makeClients();
    const res = await adminDeleteMember({
      memberId: USER_ID.toUpperCase(),
      confirmEmail: "admin@x.com",
      acknowledgeForfeit: true,
    });
    expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.getUserById).not.toHaveBeenCalled();
    expect(m.rpc).not.toHaveBeenCalled();
    expect(m.deleteUser).not.toHaveBeenCalled();
  });

  it("passes a lowercased member id to every later call", async () => {
    const m = makeClients();
    const res = await adminDeleteMember({
      memberId: MEMBER_ID.toUpperCase(),
      confirmEmail: "member@x.com",
      acknowledgeForfeit: true,
    });
    expect(res).toEqual({ ok: true, data: null });
    expect(m.getUserById).toHaveBeenCalledWith(MEMBER_ID);
    expect(m.rpc).toHaveBeenCalledWith("delete_account", { p_user_id: MEMBER_ID });
    expect(m.deleteUser).toHaveBeenCalledWith(MEMBER_ID);
  });

  it("refuses a non-admin caller", async () => {
    getCurrentUser.mockResolvedValue({ id: USER_ID, email: "me@x.com", role: "host" });
    const m = makeClients();
    const res = await adminDeleteMember({ memberId: MEMBER_ID, confirmEmail: "member@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.getUserById).not.toHaveBeenCalled();
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("rejects a mismatched member email without calling the RPC", async () => {
    const m = makeClients();
    const res = await adminDeleteMember({ memberId: MEMBER_ID, confirmEmail: "admin@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "validation" });
    expect(m.getUserById).toHaveBeenCalledWith(MEMBER_ID);
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("requires acknowledgeForfeit when the member has an active membership", async () => {
    const m = makeClients({ activeMemberships: [{ id: "m1" }] });
    const res = await adminDeleteMember({ memberId: MEMBER_ID, confirmEmail: "member@x.com", acknowledgeForfeit: false });
    expect(res).toMatchObject({ ok: false, code: "validation" });
    expect(m.query.eq).toHaveBeenCalledWith("user_id", MEMBER_ID);
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("returns not_found when the member does not exist", async () => {
    const m = makeClients({ targetEmail: null });
    const res = await adminDeleteMember({ memberId: MEMBER_ID, confirmEmail: "member@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "not_found" });
    expect(m.rpc).not.toHaveBeenCalled();
  });

  it("deletes the member and keeps the admin signed in", async () => {
    const memberPaths = [`${MEMBER_ID}/avatar.jpg`];
    const m = makeClients({ rpcResults: [{ data: memberPaths, error: null }] });
    const res = await adminDeleteMember({
      memberId: MEMBER_ID,
      confirmEmail: " Member@X.com",
      acknowledgeForfeit: false,
    });
    expect(res).toEqual({ ok: true, data: null });
    expect(m.rpc).toHaveBeenCalledWith("delete_account", { p_user_id: MEMBER_ID });
    expect(m.remove).toHaveBeenCalledWith(memberPaths);
    expect(m.deleteUser).toHaveBeenCalledWith(MEMBER_ID);
    expect(m.calls).toEqual(["rpc", "remove", "deleteUser"]);
    expect(m.signOut).not.toHaveBeenCalled();
    expect(revalidatePath).toHaveBeenCalledWith("/admin");
  });

  it("retries on JB031 like the self delete", async () => {
    const m = makeClients({ rpcResults: [jb("JB031")] });
    const res = await adminDeleteMember({ memberId: MEMBER_ID, confirmEmail: "member@x.com", acknowledgeForfeit: true });
    expect(res).toMatchObject({ ok: false, code: "account_deletion_retry" });
    expect(m.rpc).toHaveBeenCalledTimes(3);
    expect(m.deleteUser).not.toHaveBeenCalled();
  });
});

describe("getMemberEmailForDeletion", () => {
  beforeEach(() => {
    getCurrentUser.mockResolvedValue({ id: USER_ID, email: "admin@x.com", role: "admin" });
  });

  it("refuses a non-admin without calling the service client", async () => {
    getCurrentUser.mockResolvedValue({ id: USER_ID, email: "me@x.com", role: "host" });
    const m = makeClients();
    const res = await getMemberEmailForDeletion({ memberId: MEMBER_ID });
    expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    expect(m.getUserById).not.toHaveBeenCalled();
  });

  it("refuses the admin's own id, including uppercase", async () => {
    const m = makeClients();
    for (const memberId of [USER_ID, USER_ID.toUpperCase()]) {
      const res = await getMemberEmailForDeletion({ memberId });
      expect(res).toMatchObject({ ok: false, code: "not_authorized" });
    }
    expect(m.getUserById).not.toHaveBeenCalled();
  });

  it("returns only the email of another member", async () => {
    const m = makeClients();
    const res = await getMemberEmailForDeletion({ memberId: MEMBER_ID.toUpperCase() });
    expect(res).toEqual({ ok: true, data: { email: "member@x.com" } });
    expect(m.getUserById).toHaveBeenCalledWith(MEMBER_ID);
  });
});

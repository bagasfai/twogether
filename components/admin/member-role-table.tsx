"use client";

import { UserAvatar } from "@/components/ui/user-avatar";
import { useTransition } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { setUserRole } from "@/lib/actions/admin";
import { adminDeleteMember, getMemberEmailForDeletion } from "@/lib/actions/account";
import { DeleteAccountDialog, type DeleteMembershipSummary } from "@/components/profile/delete-account-dialog";
import type { AdminMembershipRow } from "@/lib/dal/memberships";
import type { MemberRow } from "@/lib/dal/admin";
import type { Database } from "@/types/supabase";
import { formatDate } from "@/lib/format/datetime";

type UserRole = Database["public"]["Enums"]["user_role"];

const ROLE_LABEL: Record<UserRole, string> = {
  member: "Member",
  host: "Host",
  admin: "Admin",
};

function summarizeMembership(memberships: AdminMembershipRow[], userId: string): DeleteMembershipSummary | null {
  const now = Date.now();
  const live = memberships.filter(
    (m) => m.userId === userId && m.cancelledAt === null && (m.expiresAt === null || new Date(m.expiresAt).getTime() > now),
  );
  if (live.length === 0) return null;
  const quotaLeft = live.reduce((sum, m) => sum + Math.max(m.quotaTotal - m.quotaUsed, 0), 0);
  const expiries = live.map((m) => m.expiresAt).filter((v): v is string => v !== null);
  const expiresAt = expiries.length === live.length ? expiries.reduce((a, b) => (a > b ? a : b)) : null;
  return { quotaLeft, expiresAt };
}

export function MemberRoleTable({
  members,
  currentUserId,
  memberships,
}: {
  members: MemberRow[];
  currentUserId: string;
  memberships: AdminMembershipRow[];
}) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();

  const changeRole = (userId: string, role: UserRole) =>
    startTransition(async () => {
      const result = await setUserRole(userId, role);
      if (result.ok) toast.success("Role updated");
      else toast.error(result.message);
    });

  return (
    <Table>
      <TableHeader>
        <TableRow>
          <TableHead>Member</TableHead>
          <TableHead>Joined</TableHead>
          <TableHead className="text-right">Role</TableHead>
          <TableHead className="text-right">Actions</TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {members.map((member) => (
          <TableRow key={member.id}>
            <TableCell>
              <span className="flex items-center gap-2">
                <UserAvatar name={member.fullName} id={member.id} src={member.avatarUrl} size="sm" />
                <span>{member.fullName ?? "Unnamed player"}</span>
              </span>
            </TableCell>
            <TableCell>{formatDate(member.createdAt)}</TableCell>
            <TableCell className="text-right">
              {member.id === currentUserId ? (
                <span className="text-sm text-muted-foreground">{ROLE_LABEL[member.role]} (you)</span>
              ) : (
                <Select
                  value={member.role}
                  disabled={pending}
                  onValueChange={(value) => changeRole(member.id, value as UserRole)}
                >
                  <SelectTrigger className="ml-auto w-32">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="member">Member</SelectItem>
                    <SelectItem value="host">Host</SelectItem>
                    <SelectItem value="admin">Admin</SelectItem>
                  </SelectContent>
                </Select>
              )}
            </TableCell>
            <TableCell className="text-right">
              {member.id === currentUserId ? null : (
                <DeleteAccountDialog
                  mode="admin"
                  triggerLabel="Delete member"
                  targetName={member.fullName ?? "this member"}
                  membership={summarizeMembership(memberships, member.id)}
                  loadEmail={() => getMemberEmailForDeletion({ memberId: member.id })}
                  submit={async (values) => {
                    const result = await adminDeleteMember({ memberId: member.id, ...values });
                    if (result.ok) {
                      toast.success("Member deleted");
                      router.refresh();
                    }
                    return result;
                  }}
                />
              )}
            </TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
}

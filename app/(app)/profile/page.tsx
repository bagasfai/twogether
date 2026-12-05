import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { getMyProfile } from "@/lib/dal/profile";
import { getMyMemberships } from "@/lib/dal/memberships";
import { requireUser } from "@/lib/dal/user";
import { AvatarUploader } from "@/components/profile/avatar-uploader";
import { AccountDataSection } from "@/components/profile/account-data-section";
import { ProfileForm } from "@/components/profile/profile-form";

export const metadata: Metadata = { title: "Profile" };

export default async function ProfilePage() {
  const user = await requireUser("/profile");
  const profile = await getMyProfile();
  if (!profile) notFound();

  const now = new Date().getTime();
  const active = (await getMyMemberships()).filter(
    (m) => m.cancelledAt === null && (m.expiresAt === null || new Date(m.expiresAt).getTime() > now),
  );
  const membership =
    active.length === 0
      ? null
      : {
          quotaLeft: active.reduce((sum, m) => sum + m.quotaLeft, 0),
          expiresAt: active.some((m) => m.expiresAt === null)
            ? null
            : (active.map((m) => m.expiresAt as string).sort().at(-1) ?? null),
        };

  return (
    <div className="mx-auto max-w-md">
      <AvatarUploader userId={user.id} name={profile.fullName} initialUrl={profile.avatarUrl} />
      <ProfileForm
        defaultValues={{
          fullName: profile.fullName ?? "",
          phone: profile.phone ?? "",
          gender: profile.gender ?? undefined,
          emailReminders: profile.emailReminders,
        }}
      />
      <AccountDataSection email={user.email ?? ""} membership={membership} />
    </div>
  );
}

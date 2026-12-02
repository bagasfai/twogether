"use client";

import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { deleteAccount } from "@/lib/actions/account";
import { DeleteAccountDialog, type DeleteMembershipSummary } from "@/components/profile/delete-account-dialog";

type AccountDataSectionProps = {
  email: string;
  membership: DeleteMembershipSummary | null;
};

export function AccountDataSection({ email, membership }: AccountDataSectionProps) {
  return (
    <div className="mt-6 flex flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle>Your data</CardTitle>
          <CardDescription>Download a copy of the personal data we hold about you as a JSON file.</CardDescription>
        </CardHeader>
        <CardContent>
          <Button asChild variant="outline">
            <a href="/api/me/export" download>
              Download my data
            </a>
          </Button>
        </CardContent>
      </Card>
      <Card>
        <CardHeader>
          <CardTitle>Delete account</CardTitle>
          <CardDescription>Permanently delete your account and personal data. This can&apos;t be undone.</CardDescription>
        </CardHeader>
        <CardContent>
          <DeleteAccountDialog targetEmail={email} membership={membership} submit={deleteAccount} />
        </CardContent>
      </Card>
    </div>
  );
}

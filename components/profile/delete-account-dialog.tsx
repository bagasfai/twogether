"use client";

import { useState, useTransition } from "react";
import { useForm, useWatch } from "react-hook-form";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { zodResolver } from "@hookform/resolvers/zod";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import {
  Dialog,
  DialogClose,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Form, FormControl, FormField, FormItem, FormLabel, FormMessage } from "@/components/ui/form";
import { Input } from "@/components/ui/input";
import type { ActionResult } from "@/lib/actions/result";
import { formatDate } from "@/lib/format/datetime";
import { deleteAccountSchema, emailsMatch, type DeleteAccountInput } from "@/lib/validation/account";

export type DeleteMembershipSummary = { quotaLeft: number; expiresAt: string | null };

type DeleteAccountDialogProps = {
  targetEmail?: string;
  membership: DeleteMembershipSummary | null;
  submit: (input: DeleteAccountInput) => Promise<ActionResult<null> | undefined>;
  triggerLabel?: string;
  mode?: "self" | "admin";
  targetName?: string;
  loadEmail?: () => Promise<ActionResult<{ email: string }>>;
};

type EmailState = { status: "idle" | "loading" } | { status: "ready"; email: string } | { status: "failed"; message: string };

export function DeleteAccountDialog({
  targetEmail: selfEmail,
  membership,
  submit,
  triggerLabel = "Delete account",
  mode = "self",
  targetName,
  loadEmail,
}: DeleteAccountDialogProps) {
  const admin = mode === "admin";
  const [emailState, setEmailState] = useState<EmailState>({ status: "idle" });
  const targetEmail = admin ? (emailState.status === "ready" ? emailState.email : null) : (selfEmail ?? "");
  const who = admin ? (targetName ?? "this member") : null;
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [forfeitRequired, setForfeitRequired] = useState(false);
  const [ownsSeries, setOwnsSeries] = useState(false);
  const showForfeit = membership !== null || forfeitRequired;
  const [pending, startTransition] = useTransition();
  const form = useForm<DeleteAccountInput>({
    resolver: zodResolver(deleteAccountSchema),
    defaultValues: { confirmEmail: "", acknowledgeForfeit: false },
  });

  const typed = useWatch({ control: form.control, name: "confirmEmail" });
  const acknowledged = useWatch({ control: form.control, name: "acknowledgeForfeit" });
  const canSubmit = targetEmail !== null && emailsMatch(typed, targetEmail) && (!showForfeit || acknowledged);

  function onOpenChange(next: boolean) {
    if (pending) return;
    setOpen(next);
    if (!next) {
      form.reset();
      setForfeitRequired(false);
      setOwnsSeries(false);
      if (admin) setEmailState({ status: "idle" });
      return;
    }
    if (admin && loadEmail) {
      setEmailState({ status: "loading" });
      void loadEmail().then((result) => {
        if (result.ok) setEmailState({ status: "ready", email: result.data.email });
        else setEmailState({ status: "failed", message: result.message });
      });
    }
  }

  const onSubmit = form.handleSubmit((values) => {
    if (targetEmail === null || !emailsMatch(values.confirmEmail, targetEmail)) {
      form.setError("confirmEmail", { message: "Email doesn't match." });
      return;
    }

    startTransition(async () => {
      const result = await submit(values);
      // Success redirects, which resolves to undefined instead of a result.
      if (!result || result.ok) return;
      if (result.code === "not_authenticated") {
        router.replace("/");
        router.refresh();
        return;
      }
      const forfeitError = result.fieldErrors?.acknowledgeForfeit?.[0];
      if (forfeitError) {
        setForfeitRequired(true);
        form.setError("acknowledgeForfeit", { message: forfeitError });
        return;
      }
      setOwnsSeries(result.code === "account_owns_series");
      form.setError("root", { message: result.message });
    });
  });

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogTrigger asChild>
        <Button type="button" variant="destructive">
          {triggerLabel}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{admin ? `Delete ${who}` : "Delete account"}</DialogTitle>
          <DialogDescription>
            {admin
              ? `This permanently removes ${who}'s profile, avatar, registrations and personal details. Their past attendance stays in session and community totals without their name, as "Former member".`
              : 'This permanently removes your profile, avatar, registrations and personal details. Your past attendance stays in session and community totals without your name, as "Former member".'}
          </DialogDescription>
        </DialogHeader>
        <Form {...form}>
          <form onSubmit={onSubmit} className="flex flex-col gap-4">
            {showForfeit ? (
              <FormField
                control={form.control}
                name="acknowledgeForfeit"
                render={({ field }) => (
                  <FormItem>
                    <div className="flex flex-row items-start gap-3">
                      <FormControl>
                        <Checkbox checked={field.value} onCheckedChange={(checked) => field.onChange(checked === true)} />
                      </FormControl>
                      <FormLabel className="text-sm font-normal leading-snug">
                        {membership ? (
                          <>
                            {admin ? `${who} has` : "You have"} {membership.quotaLeft} sessions left on{" "}
                            {admin ? "their" : "your"} membership
                            {membership.expiresAt ? `, valid until ${formatDate(membership.expiresAt)}` : ""}. Deleting{" "}
                            {admin ? "the" : "your"} account gives them up. This can&apos;t be undone.
                          </>
                        ) : admin ? (
                          <>This member has an active membership. Deleting the account gives it up. This can&apos;t be undone.</>
                        ) : (
                          <>You have an active membership. Deleting your account gives it up. This can&apos;t be undone.</>
                        )}
                      </FormLabel>
                    </div>
                    <FormMessage />
                  </FormItem>
                )}
              />
            ) : null}
            <FormField
              control={form.control}
              name="confirmEmail"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>
                    {targetEmail !== null
                      ? `Type ${targetEmail} to confirm`
                      : emailState.status === "failed"
                        ? "Email unavailable"
                        : "Loading email..."}
                  </FormLabel>
                  <FormControl>
                    <Input
                      {...field}
                      type="email"
                      autoComplete="off"
                      placeholder={targetEmail ?? ""}
                      disabled={targetEmail === null}
                    />
                  </FormControl>
                  <FormMessage />
                </FormItem>
              )}
            />
            {emailState.status === "failed" ? (
              <p role="alert" className="text-sm text-destructive">
                {emailState.message}
              </p>
            ) : null}
            {form.formState.errors.root ? (
              <p role="alert" className="text-sm text-destructive">
                {form.formState.errors.root.message}
                {ownsSeries ? (
                  <>
                    {" "}
                    <Link href="/series" className="underline underline-offset-4">
                      Manage series
                    </Link>
                  </>
                ) : null}
              </p>
            ) : null}
            <DialogFooter className="gap-2">
              <DialogClose asChild>
                <Button type="button" variant="outline" disabled={pending}>
                  {admin ? "Cancel" : "Keep my account"}
                </Button>
              </DialogClose>
              <Button type="submit" variant="destructive" disabled={!canSubmit || pending}>
                {pending ? "Deleting..." : admin ? "Delete member" : "Delete my account"}
              </Button>
            </DialogFooter>
          </form>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

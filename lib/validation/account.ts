import { z } from "zod";

export const deleteAccountSchema = z.object({
  confirmEmail: z.string(),
  acknowledgeForfeit: z.boolean(),
});

export const adminDeleteMemberSchema = deleteAccountSchema.extend({
  memberId: z.uuid().transform((id) => id.toLowerCase()),
});

export type DeleteAccountInput = z.infer<typeof deleteAccountSchema>;
export type AdminDeleteMemberInput = z.input<typeof adminDeleteMemberSchema>;

export function emailsMatch(typed: string, actual: string): boolean {
  return typed.trim().toLowerCase() === actual.trim().toLowerCase();
}

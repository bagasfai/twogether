export type ParticipantNameParts = {
  fullName: string | null;
  guestName: string | null;
  anonymizedAt: string | null;
};

export function isFormerMember(row: { anonymizedAt: string | null }): boolean {
  return row.anonymizedAt !== null;
}

export function participantDisplayName(row: ParticipantNameParts): string {
  if (isFormerMember(row)) return "Former member";
  return row.fullName ?? row.guestName ?? "Unnamed player";
}

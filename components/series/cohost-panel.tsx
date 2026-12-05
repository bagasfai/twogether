"use client";

import { useState, useTransition } from "react";
import { toast } from "sonner";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { ConfirmActionButton } from "@/components/sessions/confirm-action-button";
import { addSeriesCohost, removeSeriesCohost, transferSeriesOwnership } from "@/lib/actions/series";
import type { SeriesHost, SeriesHostCandidate } from "@/lib/dal/series";

const BUTTON_CLASS = "h-11 md:h-9";

function displayName(name: string | null): string {
  return name ?? "Former member";
}

export function CohostPanel({
  seriesId,
  hosts,
  isOwner,
  candidates,
}: {
  seriesId: string;
  hosts: SeriesHost[];
  isOwner: boolean;
  candidates: SeriesHostCandidate[];
}) {
  const [pending, startTransition] = useTransition();
  const [selected, setSelected] = useState("");

  const hostIds = new Set(hosts.map((host) => host.userId));
  const available = candidates.filter((candidate) => !hostIds.has(candidate.userId));

  const add = () =>
    startTransition(async () => {
      const result = await addSeriesCohost(seriesId, selected);
      if (result.ok) {
        toast.success("Co-host added");
        setSelected("");
      } else {
        toast.error(result.message);
      }
    });

  const remove = (userId: string) =>
    startTransition(async () => {
      const result = await removeSeriesCohost(seriesId, userId);
      if (result.ok) toast.success("Co-host removed");
      else toast.error(result.message);
    });

  const transfer = (userId: string) =>
    startTransition(async () => {
      const result = await transferSeriesOwnership(seriesId, userId);
      if (result.ok) toast.success("Ownership transferred");
      else toast.error(result.message);
    });

  return (
    <Card>
      <CardHeader>
        <CardTitle>Hosts</CardTitle>
      </CardHeader>
      <CardContent className="flex flex-col gap-4">
        <ul className="flex flex-col divide-y">
          {hosts.map((host) => (
            <li key={host.userId} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span className="flex items-center gap-2 text-sm">
                {displayName(host.fullName)}
                {host.role === "owner" ? <Badge variant="secondary">Owner</Badge> : null}
              </span>
              {isOwner && host.role !== "owner" ? (
                <span className="flex flex-wrap gap-2">
                  <ConfirmActionButton
                    label="Make owner"
                    title={`Make ${displayName(host.fullName)} the owner?`}
                    description="The new owner can edit the template, pause, stop and manage hosts. The current owner stays on as a co-host."
                    confirmLabel="Transfer ownership"
                    onConfirm={() => transfer(host.userId)}
                    disabled={pending}
                    variant="outline"
                    className={BUTTON_CLASS}
                  />
                  <ConfirmActionButton
                    label="Remove"
                    title={`Remove ${displayName(host.fullName)}?`}
                    description="They stop hosting the draft and scheduled weeks of this series. Weeks that are live or finished keep their hosts."
                    confirmLabel="Remove co-host"
                    onConfirm={() => remove(host.userId)}
                    disabled={pending}
                    className={BUTTON_CLASS}
                  />
                </span>
              ) : null}
            </li>
          ))}
        </ul>

        {isOwner ? (
          available.length === 0 ? (
            <p className="text-sm text-muted-foreground">Every host and admin already hosts this series.</p>
          ) : (
            <div className="flex flex-wrap items-center gap-2">
              <Select value={selected} disabled={pending} onValueChange={setSelected}>
                <SelectTrigger className="h-11 w-full sm:w-64 md:h-9" aria-label="Host to add">
                  <SelectValue placeholder="Choose a host" />
                </SelectTrigger>
                <SelectContent>
                  {available.map((candidate) => (
                    <SelectItem key={candidate.userId} value={candidate.userId}>
                      {displayName(candidate.fullName)}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
              <Button className={BUTTON_CLASS} disabled={pending || selected === ""} onClick={add}>
                Add co-host
              </Button>
            </div>
          )
        ) : null}
      </CardContent>
    </Card>
  );
}

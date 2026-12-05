"use client";

import { useTransition } from "react";
import Link from "next/link";
import { toast } from "sonner";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { skipSeriesDate, unskipSeriesDate } from "@/lib/actions/series";
import type { SeriesOccurrence } from "@/lib/dal/series";
import { formatDate } from "@/lib/format/datetime";
import { occurrenceAction } from "@/lib/series/display";

export function OccurrenceTable({
  seriesId,
  occurrences,
  canManage,
}: {
  seriesId: string;
  occurrences: SeriesOccurrence[];
  canManage: boolean;
}) {
  const [pending, startTransition] = useTransition();

  const skip = (date: string) =>
    startTransition(async () => {
      const result = await skipSeriesDate(seriesId, date);
      if (result.ok) toast.success("Week skipped");
      else toast.error(result.message);
    });

  const unskip = (date: string) =>
    startTransition(async () => {
      const result = await unskipSeriesDate(seriesId, date);
      if (result.ok) toast.success("Week restored");
      else toast.error(result.message);
    });

  return (
    <Card>
      <CardHeader>
        <CardTitle>Upcoming weeks</CardTitle>
      </CardHeader>
      <CardContent>
        {occurrences.length === 0 ? (
          <p className="text-sm text-muted-foreground">No upcoming weeks yet. Use Generate now to create them.</p>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Date</TableHead>
                <TableHead>Status</TableHead>
                <TableHead className="text-right">Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {occurrences.map((occurrence) => {
                const action = occurrenceAction(occurrence);
                return (
                  <TableRow key={occurrence.date}>
                    <TableCell className="tabular-nums">
                      {occurrence.sessionId ? (
                        <Link
                          href={`/sessions/${occurrence.sessionId}/manage`}
                          className="inline-flex min-h-11 items-center underline-offset-4 hover:underline"
                        >
                          {formatDate(occurrence.date)}
                        </Link>
                      ) : (
                        formatDate(occurrence.date)
                      )}
                    </TableCell>
                    <TableCell>
                      {occurrence.skipped ? (
                        <Badge variant="outline">Skipped</Badge>
                      ) : (
                        <Badge
                          variant={occurrence.status === "live" ? "success" : "secondary"}
                          className="capitalize"
                        >
                          {occurrence.status}
                        </Badge>
                      )}
                    </TableCell>
                    <TableCell className="text-right">
                      {action === "skip" && canManage ? (
                        <Button size="sm" variant="outline" className="h-11 md:h-9" disabled={pending} onClick={() => skip(occurrence.date)}>
                          Skip
                        </Button>
                      ) : null}
                      {action === "unskip" && canManage ? (
                        <Button size="sm" variant="outline" className="h-11 md:h-9" disabled={pending} onClick={() => unskip(occurrence.date)}>
                          Unskip
                        </Button>
                      ) : null}
                      {action === "cancel_from_session" ? (
                        <span className="text-sm whitespace-normal text-muted-foreground">Cancel from the session page</span>
                      ) : null}
                    </TableCell>
                  </TableRow>
                );
              })}
            </TableBody>
          </Table>
        )}
      </CardContent>
    </Card>
  );
}

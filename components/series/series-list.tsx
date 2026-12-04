import Link from "next/link";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { SeriesStatusBadge } from "@/components/series/series-status-badge";
import type { SeriesSummary } from "@/lib/dal/series";
import { formatDate } from "@/lib/format/datetime";
import { weekdayLabel } from "@/lib/series/display";

export function SeriesList({ series }: { series: SeriesSummary[] }) {
  return (
    <div className="flex flex-col gap-3">
      {series.map((item) => (
        <Card key={item.id}>
          <CardHeader>
            <CardTitle>
              <Link href={`/series/${item.id}`} className="inline-flex min-h-11 items-center underline-offset-4 hover:underline">
                {item.title}
              </Link>
            </CardTitle>
            <CardDescription className="tabular-nums">
              Every {weekdayLabel(item.weekday)} · {item.startTime}–{item.endTime} · {item.location}
            </CardDescription>
            <div className="flex flex-wrap gap-2 pt-1">
              <SeriesStatusBadge status={item.status} />
              {item.kind === "drilling" ? <Badge variant="outline">Drilling</Badge> : null}
            </div>
          </CardHeader>
          <CardContent className="flex flex-col gap-2 text-sm">
            <p className="tabular-nums text-muted-foreground">
              Next draft: {item.nextDraftDate ? formatDate(item.nextDraftDate) : "none"}
            </p>
            {item.lastError ? (
              <p role="alert" className="text-destructive-text">
                Last run failed: {item.lastError}
              </p>
            ) : null}
          </CardContent>
        </Card>
      ))}
    </div>
  );
}

import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PageTitle } from "@/components/app/page-title";
import { CohostPanel } from "@/components/series/cohost-panel";
import { OccurrenceTable } from "@/components/series/occurrence-table";
import { SeriesActions } from "@/components/series/series-actions";
import { SeriesForm } from "@/components/series/series-form";
import { SeriesStatusBadge } from "@/components/series/series-status-badge";
import { requireHost } from "@/lib/dal/user";
import { getSeries, listSeriesHostCandidates, listSeriesHosts, listSeriesOccurrences } from "@/lib/dal/series";
import { formatDateTime } from "@/lib/format/datetime";
import { weekdayLabel } from "@/lib/series/display";

export const metadata: Metadata = { title: "Recurring series" };

export default async function SeriesDetailPage({ params }: PageProps<"/series/[id]">) {
  const { id } = await params;
  const user = await requireHost(`/series/${id}`);

  const series = await getSeries(id);
  if (!series) notFound();

  const [occurrences, hosts, candidates] = await Promise.all([
    listSeriesOccurrences(id),
    listSeriesHosts(id),
    listSeriesHostCandidates(),
  ]);

  const isOwner =
    user.role === "admin" || hosts.some((host) => host.userId === user.id && host.role === "owner");
  const isStopped = series.status === "stopped";

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <header className="flex flex-wrap items-start justify-between gap-2">
        <PageTitle
          description={`Every ${weekdayLabel(series.weekday)} · ${series.startTime}–${series.endTime} · ${series.location}`}
        >
          {series.title}
        </PageTitle>
        <SeriesStatusBadge status={series.status} />
      </header>

      {series.lastError ? (
        <div
          role="alert"
          className="flex flex-col gap-1 rounded-lg border border-destructive/40 bg-destructive/5 p-3 text-sm"
        >
          <p className="font-medium text-destructive-text">
            The last run could not create weeks{series.lastErrorAt ? ` (${formatDateTime(series.lastErrorAt)})` : ""}.
          </p>
          <p>{series.lastError}</p>
          {series.status === "active" ? (
            <p className="text-muted-foreground">Fix the template if needed, then use Generate now to try again.</p>
          ) : null}
        </div>
      ) : null}

      <SeriesActions series={series} isOwner={isOwner} />

      <OccurrenceTable seriesId={series.id} occurrences={occurrences} canManage={!isStopped} />

      <SeriesForm mode="edit" series={series} canEditTemplate={isOwner && !isStopped} />

      <CohostPanel seriesId={series.id} hosts={hosts} isOwner={isOwner && !isStopped} candidates={candidates} />
    </div>
  );
}

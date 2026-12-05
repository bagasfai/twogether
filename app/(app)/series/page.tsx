import type { Metadata } from "next";
import Link from "next/link";
import { PageTitle } from "@/components/app/page-title";
import { SeriesList } from "@/components/series/series-list";
import { Button } from "@/components/ui/button";
import { requireHost } from "@/lib/dal/user";
import { listSeries } from "@/lib/dal/series";

export const metadata: Metadata = { title: "Recurring series" };

export default async function SeriesPage() {
  await requireHost("/series");
  const series = await listSeries();

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <PageTitle description="Weekly sessions created as drafts ahead of time. Open one to publish, skip or edit weeks.">
          Recurring series
        </PageTitle>
        <Button asChild className="max-md:min-h-11">
          <Link href="/series/new">New series</Link>
        </Button>
      </div>
      {series.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          No series yet.{" "}
          <Link href="/series/new" className="inline-flex min-h-11 items-center font-semibold text-accent-text underline underline-offset-4">
            Create one
          </Link>
          .
        </p>
      ) : (
        <SeriesList series={series} />
      )}
    </div>
  );
}

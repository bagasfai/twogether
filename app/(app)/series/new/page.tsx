import type { Metadata } from "next";
import { requireHost } from "@/lib/dal/user";
import { PageTitle } from "@/components/app/page-title";
import { SeriesForm } from "@/components/series/series-form";

export const metadata: Metadata = { title: "New series" };

export default async function NewSeriesPage() {
  await requireHost("/series/new");

  return (
    <div className="mx-auto max-w-xl">
      <PageTitle className="mb-6">New series</PageTitle>
      <SeriesForm mode="create" />
    </div>
  );
}

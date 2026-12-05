import { CardSkeleton, SkeletonPage, TitleSkeleton } from "@/components/app/page-skeletons";
import { Skeleton } from "@/components/ui/skeleton";

export default function Loading() {
  return (
    <SkeletonPage className="mx-auto w-full max-w-3xl gap-6">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <TitleSkeleton className="w-72" description />
        <Skeleton className="h-5 w-16 rounded-full" />
      </div>
      <div className="flex flex-wrap gap-2">
        <Skeleton className="h-11 w-32 md:h-9" />
        <Skeleton className="h-11 w-32 md:h-9" />
        <Skeleton className="h-11 w-48 md:h-9" />
      </div>
      <CardSkeleton lines={4} />
      <CardSkeleton lines={6} />
      <CardSkeleton lines={2} />
    </SkeletonPage>
  );
}

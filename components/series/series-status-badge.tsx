import { Badge } from "@/components/ui/badge";
import type { SeriesStatus } from "@/lib/dal/series";

const VARIANT = {
  active: "success",
  paused: "warning",
  stopped: "secondary",
} as const satisfies Record<SeriesStatus, "success" | "warning" | "secondary">;

export function SeriesStatusBadge({ status }: { status: SeriesStatus }) {
  return (
    <Badge variant={VARIANT[status]} className="capitalize">
      {status}
    </Badge>
  );
}

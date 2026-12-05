"use client";

import { useState, useTransition } from "react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { ConfirmActionButton } from "@/components/sessions/confirm-action-button";
import {
  applySeriesTemplate,
  generateSeriesNow,
  publishSeriesDrafts,
  setSeriesStatus,
  stopSeries,
} from "@/lib/actions/series";
import type { SeriesDetail } from "@/lib/dal/series";

const BUTTON_CLASS = "h-11 md:h-9";

export function SeriesActions({ series, isOwner }: { series: SeriesDetail; isOwner: boolean }) {
  const [pending, startTransition] = useTransition();
  const [publishOpen, setPublishOpen] = useState(false);
  const [through, setThrough] = useState("");

  if (series.status === "stopped") {
    return <p className="text-sm text-muted-foreground">This series is stopped. Its sessions stay as they are.</p>;
  }

  const generate = () =>
    startTransition(async () => {
      const result = await generateSeriesNow(series.id);
      if (result.ok) toast.success(result.data.created === 1 ? "1 week created" : `${result.data.created} weeks created`);
      else toast.error(result.message);
    });

  const publish = () =>
    startTransition(async () => {
      const result = await publishSeriesDrafts(series.id, through === "" ? null : through);
      if (result.ok) {
        const { published, skipped } = result.data;
        toast.success(
          skipped > 0
            ? `${published} published. ${skipped} already started and stayed drafts.`
            : `${published} published`,
        );
        setPublishOpen(false);
        setThrough("");
      } else {
        toast.error(result.message);
      }
    });

  const applyTemplate = () =>
    startTransition(async () => {
      const result = await applySeriesTemplate(series.id);
      if (result.ok) {
        const { updated, skipped } = result.data;
        toast.success(
          skipped > 0
            ? `${updated} drafts updated. ${skipped} with registrations left as they are.`
            : `${updated} drafts updated`,
        );
      } else {
        toast.error(result.message);
      }
    });

  const toggleStatus = () =>
    startTransition(async () => {
      const next = series.status === "active" ? "paused" : "active";
      const result = await setSeriesStatus(series.id, next);
      if (result.ok) toast.success(next === "paused" ? "Series paused" : "Series resumed");
      else toast.error(result.message);
    });

  const stop = () =>
    startTransition(async () => {
      const result = await stopSeries(series.id);
      if (result.ok) {
        toast.success(
          result.data.kept > 0
            ? `Series stopped. ${result.data.deleted} drafts removed, ${result.data.kept} with players kept.`
            : `Series stopped. ${result.data.deleted} drafts removed.`,
        );
      } else {
        toast.error(result.message);
      }
    });

  return (
    <div className="flex flex-wrap items-center gap-2">
      {series.status === "active" ? (
        <Button className={BUTTON_CLASS} disabled={pending} onClick={generate}>
          {pending ? "Working…" : "Generate now"}
        </Button>
      ) : null}
      <Button variant="outline" className={BUTTON_CLASS} disabled={pending} onClick={() => setPublishOpen(true)}>
        Publish drafts
      </Button>
      <ConfirmActionButton
        label="Apply template to drafts"
        title="Apply the template to drafts?"
        description="Every draft week without registrations is overwritten with the current template. Hand edits on those drafts are lost. Published weeks are not changed."
        confirmLabel="Apply template"
        onConfirm={applyTemplate}
        disabled={pending}
        variant="outline"
        size="default"
        className={BUTTON_CLASS}
      />
      {isOwner ? (
        <>
          <Button variant="outline" className={BUTTON_CLASS} disabled={pending} onClick={toggleStatus}>
            {series.status === "active" ? "Pause" : "Resume"}
          </Button>
          <ConfirmActionButton
            label="Stop series"
            title="Stop this series?"
            description="No new weeks are created and draft weeks without players are removed. Published sessions stay and run as usual. This can't be undone."
            confirmLabel="Stop series"
            onConfirm={stop}
            disabled={pending}
            variant="destructive"
            size="default"
            className={BUTTON_CLASS}
          />
        </>
      ) : null}

      <Dialog open={publishOpen} onOpenChange={setPublishOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Publish drafts?</DialogTitle>
            <DialogDescription>
              Published weeks appear on the public sessions list with registration open. Pick a date to publish only
              the weeks up to it.
            </DialogDescription>
          </DialogHeader>
          <div className="flex flex-col gap-2">
            <Label htmlFor="series-publish-through">Through (optional)</Label>
            <Input
              id="series-publish-through"
              type="date"
              className="h-11 md:h-9"
              value={through}
              onChange={(event) => setThrough(event.target.value)}
            />
          </div>
          <DialogFooter className="gap-2">
            <Button variant="outline" className={BUTTON_CLASS} disabled={pending} onClick={() => setPublishOpen(false)}>
              Not yet
            </Button>
            <Button className={BUTTON_CLASS} disabled={pending} onClick={publish}>
              {pending ? "Publishing…" : through === "" ? "Publish all drafts" : "Publish drafts"}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}

"use client";

import { useEffect, useTransition } from "react";
import { useRouter } from "next/navigation";
import { useForm, useWatch } from "react-hook-form";
import { zodResolver } from "@hookform/resolvers/zod";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Form, useFocusFormError, FormControl, FormDescription, FormField, FormItem, FormLabel, FormMessage } from "@/components/ui/form";
import { Input } from "@/components/ui/input";
import { createSeries, updateSeries } from "@/lib/actions/series";
import { seriesSchema, type SeriesInput } from "@/lib/validation/series";
import { applyFieldErrors } from "@/lib/forms/apply-field-errors";
import { seriesFormValues, weekdayLabel, type SeriesFormValues } from "@/lib/series/display";
import { formatDate } from "@/lib/format/datetime";
import type { SeriesDetail } from "@/lib/dal/series";

const CONTROL_CLASS =
  "border-input bg-transparent flex max-md:h-11 h-9 w-full rounded-md border px-3 py-1 text-base md:text-sm shadow-xs transition-[color,box-shadow] outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] aria-invalid:ring-destructive/20 aria-invalid:border-destructive disabled:cursor-not-allowed disabled:opacity-50";

const KIND_LABEL = { open_play: "Open play", drilling: "Drilling (coached)" } as const;

type SeriesFormProps =
  | { mode: "create" }
  | { mode: "edit"; series: SeriesDetail; canEditTemplate: boolean };

const EMPTY_VALUES: SeriesFormValues = {
  title: "",
  description: "",
  location: "",
  locationUrl: "",
  price: "",
  kind: "open_play",
  premiumSurchargeIdr: "0",
  coachCount: null,
  seatsPerCoach: null,
  courtCount: "4",
  maxParticipants: "16",
  waitlistCapacity: "4",
  startTime: "19:00",
  endTime: "22:00",
  firstDate: "",
  endsOn: "",
};

export function SeriesForm(props: SeriesFormProps) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const isEditing = props.mode === "edit";
  const readOnly = props.mode === "edit" && !props.canEditTemplate;

  const form = useForm<SeriesFormValues, unknown, SeriesInput>({
    resolver: zodResolver(seriesSchema),
    defaultValues: props.mode === "edit" ? seriesFormValues(props.series) : EMPTY_VALUES,
  });

  const kind = useWatch({ control: form.control, name: "kind" });
  const coachCount = useWatch({ control: form.control, name: "coachCount" });
  const seatsPerCoach = useWatch({ control: form.control, name: "seatsPerCoach" });
  const isDrilling = kind === "drilling";

  useEffect(() => {
    if (!isDrilling || readOnly) return;
    const coaches = Number(coachCount);
    const seats = Number(seatsPerCoach);
    const valid = Number.isInteger(coaches) && Number.isInteger(seats) && coaches >= 1 && seats >= 1;
    form.setValue("courtCount", valid ? String(coaches) : "", { shouldValidate: form.formState.isSubmitted });
    form.setValue("maxParticipants", valid ? String(coaches * seats) : "", {
      shouldValidate: form.formState.isSubmitted,
    });
  }, [isDrilling, readOnly, coachCount, seatsPerCoach, form]);

  const onKindChange = (next: "open_play" | "drilling") => {
    form.setValue("kind", next);
    if (next === "drilling") {
      form.setValue("coachCount", "1");
      form.setValue("seatsPerCoach", "6");
    } else {
      form.setValue("coachCount", null);
      form.setValue("seatsPerCoach", null);
      form.setValue("premiumSurchargeIdr", "0");
      form.setValue("courtCount", "4");
      form.setValue("maxParticipants", "16");
    }
  };

  const rootErrorRef = useFocusFormError(form.formState.errors.root);

  const onSubmit = form.handleSubmit((values) =>
    startTransition(async () => {
      if (props.mode === "edit") {
        const result = await updateSeries(props.series.id, {
          ...values,
          kind: props.series.kind,
          firstDate: props.series.firstDate,
        });
        if (result.ok) {
          toast.success("Template saved");
          router.refresh();
          return;
        }
        applyFieldErrors(form, result.fieldErrors);
        form.setError("root", { message: result.message });
        return;
      }

      const result = await createSeries(values);
      if (result.ok) {
        router.push(`/series/${result.data.id}`);
        return;
      }

      applyFieldErrors(form, result.fieldErrors);
      form.setError("root", { message: result.message });
    }),
  );

  return (
    <Card>
      <CardHeader>
        <CardTitle>{isEditing ? "Template" : "Series details"}</CardTitle>
      </CardHeader>
      <Form {...form}>
        <form onSubmit={onSubmit} className="flex flex-col gap-6">
          <CardContent>
            <fieldset disabled={readOnly} className="min-w-0 space-y-4">
              <FormField
                control={form.control}
                name="title"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Title</FormLabel>
                    <FormControl>
                      <Input placeholder="Thursday Open Play" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="description"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Description</FormLabel>
                    <FormControl>
                      <textarea
                        rows={3}
                        className={`${CONTROL_CLASS} max-md:h-auto h-auto`}
                        {...field}
                        value={field.value ?? ""}
                      />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />

              {props.mode === "edit" ? (
                <div className="flex flex-col gap-2">
                  <dl className="grid grid-cols-2 gap-4 text-sm">
                    <div className="flex flex-col gap-1">
                      <dt className="font-medium">Session type</dt>
                      <dd className="text-muted-foreground">{KIND_LABEL[props.series.kind]}</dd>
                    </div>
                    <div className="flex flex-col gap-1">
                      <dt className="font-medium">First date</dt>
                      <dd className="tabular-nums text-muted-foreground">
                        {formatDate(props.series.firstDate)} ({weekdayLabel(props.series.weekday)})
                      </dd>
                    </div>
                  </dl>
                  <FormDescription>The type and first date are fixed once a series is created.</FormDescription>
                </div>
              ) : (
                <div className="grid grid-cols-1 items-start gap-4 sm:grid-cols-2">
                  <FormField
                    control={form.control}
                    name="kind"
                    render={({ field }) => (
                      <FormItem>
                        <FormLabel>Session type</FormLabel>
                        <FormControl>
                          <select
                            className={CONTROL_CLASS}
                            name={field.name}
                            ref={field.ref}
                            onBlur={field.onBlur}
                            value={field.value}
                            onChange={(event) => onKindChange(event.target.value as "open_play" | "drilling")}
                          >
                            <option value="open_play">{KIND_LABEL.open_play}</option>
                            <option value="drilling">{KIND_LABEL.drilling}</option>
                          </select>
                        </FormControl>
                        <FormMessage />
                      </FormItem>
                    )}
                  />
                  <FormField
                    control={form.control}
                    name="firstDate"
                    render={({ field }) => (
                      <FormItem>
                        <FormLabel>First date</FormLabel>
                        <FormControl>
                          <Input type="date" {...field} />
                        </FormControl>
                        <FormDescription>The series repeats every week on this weekday.</FormDescription>
                        <FormMessage />
                      </FormItem>
                    )}
                  />
                </div>
              )}

              <div className="grid grid-cols-2 items-start gap-4">
                <FormField
                  control={form.control}
                  name="startTime"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Starts</FormLabel>
                      <FormControl>
                        <Input type="time" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="endTime"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Ends</FormLabel>
                      <FormControl>
                        <Input type="time" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              </div>

              <FormField
                control={form.control}
                name="endsOn"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Last date</FormLabel>
                    <FormControl>
                      <Input type="date" {...field} value={String(field.value ?? "")} />
                    </FormControl>
                    <FormDescription>Leave empty to repeat until you stop the series.</FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="location"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Location</FormLabel>
                    <FormControl>
                      <Input placeholder="GOR Jakarta Barat" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="locationUrl"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Map link</FormLabel>
                    <FormControl>
                      <Input type="url" {...field} value={field.value ?? ""} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />

              {isDrilling ? (
                <div className="grid grid-cols-2 items-start gap-4">
                  <FormField
                    control={form.control}
                    name="coachCount"
                    render={({ field }) => (
                      <FormItem>
                        <FormLabel>Coaches</FormLabel>
                        <FormControl>
                          <Input type="number" min={1} max={20} {...field} value={String(field.value ?? "")} />
                        </FormControl>
                        <FormMessage />
                      </FormItem>
                    )}
                  />
                  <FormField
                    control={form.control}
                    name="seatsPerCoach"
                    render={({ field }) => (
                      <FormItem>
                        <FormLabel>Seats per coach</FormLabel>
                        <FormControl>
                          <Input type="number" min={1} max={10} {...field} value={String(field.value ?? "")} />
                        </FormControl>
                        <FormMessage />
                      </FormItem>
                    )}
                  />
                </div>
              ) : null}

              <div className="grid grid-cols-3 items-start gap-4">
                <FormField
                  control={form.control}
                  name="courtCount"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Courts</FormLabel>
                      <FormControl>
                        <Input
                          type="number"
                          min={1}
                          {...field}
                          value={String(field.value ?? "")}
                          readOnly={isDrilling}
                          tabIndex={isDrilling ? -1 : undefined}
                        />
                      </FormControl>
                      {isDrilling ? <FormDescription>One per coach.</FormDescription> : null}
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="maxParticipants"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Capacity</FormLabel>
                      <FormControl>
                        <Input
                          type="number"
                          min={1}
                          {...field}
                          value={String(field.value ?? "")}
                          readOnly={isDrilling}
                          tabIndex={isDrilling ? -1 : undefined}
                        />
                      </FormControl>
                      {isDrilling ? <FormDescription>Coaches x seats.</FormDescription> : null}
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="waitlistCapacity"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Waitlist</FormLabel>
                      <FormControl>
                        <Input type="number" min={0} {...field} value={String(field.value ?? "")} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              </div>

              <FormField
                control={form.control}
                name="price"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Price per player (Rp)</FormLabel>
                    <FormControl>
                      <Input type="number" min={0} placeholder="45000" {...field} value={String(field.value ?? "")} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />

              {isDrilling ? (
                <FormField
                  control={form.control}
                  name="premiumSurchargeIdr"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Premium surcharge (Rp)</FormLabel>
                      <FormControl>
                        <Input type="number" min={0} placeholder="25000" {...field} value={String(field.value ?? "")} />
                      </FormControl>
                      <FormDescription>
                        What premium members pay instead of the price. Premium seats are not charged the full price.
                      </FormDescription>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              ) : null}

              {form.formState.errors.root ? (
                <p ref={rootErrorRef} role="alert" tabIndex={-1} className="text-sm text-destructive-text outline-none">{form.formState.errors.root.message}</p>
              ) : null}

              <FormDescription>
                {isEditing
                  ? "Saving changes the template for weeks generated from now on. Use Apply template to drafts to update drafts that already exist."
                  : "Weeks are created as drafts, visible only to hosts. Publish them when you are ready to open registration."}
              </FormDescription>
            </fieldset>
          </CardContent>
          {readOnly ? null : (
            <CardFooter>
              <Button type="submit" disabled={pending} className="w-full">
                {pending ? (isEditing ? "Saving…" : "Creating…") : isEditing ? "Save template" : "Create series"}
              </Button>
            </CardFooter>
          )}
        </form>
      </Form>
    </Card>
  );
}

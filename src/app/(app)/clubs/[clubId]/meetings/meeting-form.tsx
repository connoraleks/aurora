"use client";

import { useActionState, useState, useSyncExternalStore } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input, Textarea } from "@/components/ui/field";
import { saveMeetingAction, type MeetingFormState } from "./actions";

const selectClass =
  "h-10 w-full rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink hover:border-line-strong";

const DURATIONS = [
  { minutes: 60, label: "1 hour" },
  { minutes: 90, label: "1½ hours" },
  { minutes: 120, label: "2 hours" },
  { minutes: 180, label: "3 hours" },
];

const noopSubscribe = () => () => {};
// The zone list comes from the browser after hydration, so server and client markup match.
let cachedZones: string[] | undefined;
const clientZones = () => (cachedZones ??= Intl.supportedValuesOf("timeZone"));
const NO_ZONES: string[] = [];
const serverZones = () => NO_ZONES;

export interface MeetingFormValues {
  meetingId?: string;
  title: string;
  startsLocal: string;
  timezone: string | null;
  durationMinutes: number;
  location: string;
  videoUrl: string;
  notes: string;
  clubBookId: string;
}

export function MeetingForm({
  clubId,
  values,
  books,
}: {
  clubId: string;
  values: MeetingFormValues;
  books: { id: string; title: string }[];
}) {
  const [state, action, pending] = useActionState<MeetingFormState, FormData>(saveMeetingAction, {});
  // New meetings default to the organiser's own zone (read after hydration; UTC on the server).
  const browserZone = useSyncExternalStore(
    noopSubscribe,
    () => Intl.DateTimeFormat().resolvedOptions().timeZone,
    () => "UTC",
  );
  const [chosenZone, setTimezone] = useState<string | null>(values.timezone);
  const timezone = chosenZone ?? browserZone;
  const allZones = useSyncExternalStore(noopSubscribe, clientZones, serverZones);
  const zones = allZones.includes(timezone) ? allZones : [timezone, ...allZones];
  const err = state.fieldErrors ?? {};

  return (
    <form action={action} className="flex flex-col gap-5">
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="meetingId" value={values.meetingId ?? ""} />

      <Field label="Title" error={err.title}>
        {(p) => <Input {...p} name="title" defaultValue={values.title} maxLength={120} required placeholder="Piranesi, part one" />}
      </Field>

      <div className="grid grid-cols-1 gap-5 sm:grid-cols-2">
        <Field label="Starts" error={err.startsLocal}>
          {(p) => <Input {...p} name="startsLocal" type="datetime-local" defaultValue={values.startsLocal} required />}
        </Field>
        <Field label="Length" error={err.durationMinutes}>
          {(p) => (
            <select {...p} name="durationMinutes" defaultValue={String(values.durationMinutes)} className={selectClass}>
              {DURATIONS.map((d) => (
                <option key={d.minutes} value={d.minutes}>
                  {d.label}
                </option>
              ))}
            </select>
          )}
        </Field>
      </div>

      <Field label="Time zone" hint="Everyone sees the time in their own zone; this is the zone you typed it in." error={err.timezone}>
        {(p) => (
          <select {...p} name="timezone" value={timezone} onChange={(e) => setTimezone(e.target.value)} className={selectClass}>
            {zones.map((z) => (
              <option key={z} value={z}>
                {z.replaceAll("_", " ")}
              </option>
            ))}
          </select>
        )}
      </Field>

      <Field label="Where" hint="Optional. An address, a café, or leave blank for online only." error={err.location}>
        {(p) => <Input {...p} name="location" defaultValue={values.location} maxLength={300} />}
      </Field>
      <Field label="Video link" hint="Optional. Zoom, Meet, Discord…" error={err.videoUrl}>
        {(p) => <Input {...p} name="videoUrl" type="url" defaultValue={values.videoUrl} placeholder="https://" maxLength={500} />}
      </Field>

      {books.length > 0 ? (
        <Field label="Book" error={err.clubBookId}>
          {(p) => (
            <select {...p} name="clubBookId" defaultValue={values.clubBookId} className={selectClass}>
              <option value="">None</option>
              {books.map((b) => (
                <option key={b.id} value={b.id}>
                  {b.title}
                </option>
              ))}
            </select>
          )}
        </Field>
      ) : (
        // Nothing to choose from, but the save still needs the field (and an edit keeps its book).
        <input type="hidden" name="clubBookId" value={values.clubBookId} />
      )}

      <Field label="Notes" hint="Optional. What to read by, what to bring." error={err.notes}>
        {(p) => <Textarea {...p} name="notes" defaultValue={values.notes} maxLength={4000} />}
      </Field>

      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Saving…" : values.meetingId ? "Save changes" : "Schedule meeting"}
        </Button>
      </div>
    </form>
  );
}

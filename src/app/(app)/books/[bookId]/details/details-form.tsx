"use client";

import { useActionState, useState, type ComponentProps } from "react";
import { BackField } from "@/components/back-trail";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { COMIC_KIND_LABEL, COMIC_KINDS, type ComicKind } from "@/domain/comics";
import { GENRES } from "@/domain/genres";
import { FORMATS, LABELS } from "@/domain/settings";
import { cn } from "@/lib/cn";
import { saveBookDetailsAction, type FormState } from "../../actions";

export interface SeriesFields {
  name: string;
  position: string;
}

function Select({ className, ...props }: ComponentProps<"select">) {
  return <select className={cn("h-11 w-full rounded-xl border border-field-edge bg-surface-sunken px-3 text-base text-ink", className)} {...props} />;
}

/** Series, genre, format and kind of comic in one form with one Save. The shortcuts under the series only fill it in. */
export function DetailsForm({
  bookId,
  series: saved,
  guessed,
  bookSeries,
  genre: savedGenre,
  format: savedFormat,
  kind: savedKind,
}: {
  bookId: string;
  series: SeriesFields;
  /** The series was read from the title rather than given by the reader or the catalog. */
  guessed: boolean;
  /** What the book itself says, for going back to it. */
  bookSeries: SeriesFields;
  genre: string;
  /** Empty when the reader hasn't said. */
  format: string;
  /** Null when you can't change what kind of comic it is. */
  kind: { now: ComicKind | null } | null;
}) {
  const [state, action, pending] = useActionState<FormState, FormData>(saveBookDetailsAction, {});
  // Kept here, so a message about one field never clears the others.
  const [series, setSeries] = useState(saved);
  const [genre, setGenre] = useState(savedGenre);
  const [format, setFormat] = useState(savedFormat);
  const [kind, setKind] = useState<string>(savedKind?.now ?? "");
  const inSeries = series.name !== "" || series.position !== "";
  const likeBook = series.name === bookSeries.name && series.position === bookSeries.position;

  return (
    <form action={action} className="flex flex-col gap-6">
      <input type="hidden" name="bookId" value={bookId} />
      <BackField href={`/books/${bookId}`} />
      <div className="flex flex-col gap-2">
        <div className="grid gap-3 sm:grid-cols-[1fr_8rem]">
          <Field label="Series">
            {(props) => (
              <Input
                {...props}
                name="seriesName"
                value={series.name}
                onChange={(e) => setSeries({ ...series, name: e.target.value })}
                maxLength={120}
                placeholder="Not in a series"
                className="h-11"
              />
            )}
          </Field>
          <Field label="Number">
            {(props) => (
              <Input
                {...props}
                name="seriesPosition"
                inputMode="decimal"
                value={series.position}
                onChange={(e) => setSeries({ ...series, position: e.target.value })}
                placeholder="3"
                className="h-11"
              />
            )}
          </Field>
        </div>
        {guessed && series.name === saved.name && <p className="text-sm text-ink-muted">Guessed from the title.</p>}
        {(inSeries || !likeBook) && (
          <div className="flex flex-wrap gap-1">
            {inSeries && (
              <Button type="button" size="sm" variant="ghost" onClick={() => setSeries({ name: "", position: "" })}>
                Not in a series
              </Button>
            )}
            {!likeBook && bookSeries.name && (
              <Button type="button" size="sm" variant="ghost" onClick={() => setSeries(bookSeries)}>
                Use the book&apos;s series
              </Button>
            )}
          </div>
        )}
      </div>
      <Field label="Genre" hint="Which shelf it sits on when you group your Library by genre.">
        {(props) => (
          <Select {...props} name="genre" value={genre} onChange={(e) => setGenre(e.target.value)}>
            <option value="">The book&apos;s own genre</option>
            {GENRES.map((g) => (
              <option key={g.slug} value={g.slug}>
                {g.label}
              </option>
            ))}
          </Select>
        )}
      </Field>
      <Field label="Format" hint="How you read it. Your reader portrait counts it.">
        {(props) => (
          <Select {...props} name="format" value={format} onChange={(e) => setFormat(e.target.value)}>
            <option value="">Not set</option>
            {FORMATS.map((f) => (
              <option key={f} value={f}>
                {LABELS.format[f]}
              </option>
            ))}
          </Select>
        )}
      </Field>
      {savedKind && (
        <Field label="Kind of comic" hint="Changes the book for everyone who has it.">
          {(props) => (
            <Select {...props} name="kind" value={kind} onChange={(e) => setKind(e.target.value)}>
              {!savedKind.now && <option value="">Not a comic</option>}
              {COMIC_KINDS.map((k) => (
                <option key={k} value={k}>
                  {COMIC_KIND_LABEL[k]}
                </option>
              ))}
            </Select>
          )}
        </Field>
      )}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Button type="submit" disabled={pending} className="self-start">
        {pending ? "Saving…" : "Save"}
      </Button>
    </form>
  );
}

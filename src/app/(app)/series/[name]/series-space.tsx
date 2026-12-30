"use client";

import Link from "next/link";
import { useEffect, useMemo, useState, useTransition } from "react";
import { CandidateRow, LibraryRow, useCandidates } from "@/components/candidate-list";
import { ResultList, SeriesStack } from "@/components/result-row";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { showNote } from "@/components/ui/note";
import { candidateKey } from "@/domain/book-search";
import type { AuthorShelfEntry, AuthorTile } from "@/domain/author-page";
import { authorHref } from "@/domain/author-search";
import { LIBRARY_STATUS_LABELS } from "@/domain/search";
import { ADD_REST_ASKS, ADD_REST_MOST, addRestLabel, numberedTitle, seriesCountLine, seriesSpace } from "@/domain/series-search";
import { counted } from "@/domain/words";
import type { SeriesBooks } from "@/lib/series";
import { addSeriesBooksAction } from "../actions";

/** The page under its Back link. Your books come with it; the catalogs' are asked for once it's up. */
export function SeriesSpaceView({ name, author: asked, mine }: { name: string; author: string | null; mine: AuthorShelfEntry[] }) {
  const [catalog, setCatalog] = useState<SeriesBooks | null>(null);
  const [failed, setFailed] = useState(false);
  const [asking, setAsking] = useState(false);
  const [adding, startAdding] = useTransition();
  const candidates = useCandidates();

  useEffect(() => {
    const controller = new AbortController();
    const params = new URLSearchParams({ name });
    if (asked) params.set("author", asked);
    fetch(`/api/v1/series/books?${params}`, { signal: controller.signal })
      .then(async (res) => {
        if (!res.ok) throw new Error(String(res.status));
        setCatalog((await res.json()) as SeriesBooks);
      })
      .catch((error) => {
        if ((error as Error).name !== "AbortError") setFailed(true);
      });
    return () => controller.abort();
  }, [name, asked]);

  const author = asked ?? catalog?.author ?? mine[0]?.book.authors[0] ?? null;
  const space = useMemo(() => seriesSpace(name, author, mine, catalog?.books ?? []), [name, author, mine, catalog]);
  const loading = !catalog && !failed;
  // A row added here keeps its "Reading it now?" when the page comes back with the book as yours.
  const fromHere = new Map([...candidates.added].map(([key, a]) => [a.bookId, catalog?.books.find((b) => candidateKey(b) === key)]));
  const missing = space.missing.filter((t) => !candidates.added.has(candidateKey(t.candidate!)));
  const mineNow = space.tiles.length - missing.length;
  const label = catalog ? addRestLabel({ mine: mineNow, missing }) : null;

  async function addRest(): Promise<{ error?: string }> {
    const fd = new FormData();
    fd.set("candidates", JSON.stringify(missing.slice(0, ADD_REST_MOST).map((t) => t.candidate)));
    const { error, added = 0 } = await addSeriesBooksAction(fd).catch(() => ({ error: "Couldn't add them. Try again.", added: 0 }));
    if (error) return { error };
    showNote({ text: `Added ${counted(added, "book")} to Want to read` });
    setAsking(false);
    return {};
  }

  return (
    <>
      <header className="flex items-center gap-4">
        <SeriesStack large name={name} books={space.tiles} />
        <div className="flex min-w-0 flex-col gap-1">
          <h1 className="font-display text-3xl font-semibold tracking-tight text-balance text-ink sm:text-4xl">{name}</h1>
          <p className="text-sm text-ink-muted">
            Series
            {author && (
              <>
                {" · "}
                <Link href={authorHref(author)} className="tap-target hover:text-ink hover:underline">
                  {author}
                </Link>
              </>
            )}
          </p>
          {space.tiles.length > 0 && !loading && <p className="text-sm text-ink-muted">{seriesCountLine({ tiles: space.tiles, mine: mineNow })}</p>}
        </div>
      </header>

      {label &&
        (asking ? (
          <AskFirst
            question={`Add ${counted(Math.min(missing.length, ADD_REST_MOST), "book")} to Want to read?`}
            detail="You can take any of them off again."
            confirmLabel="Add them"
            fields={{}}
            action={addRest}
            onCancel={() => setAsking(false)}
          />
        ) : (
          <Button
            size="lg"
            className="w-full"
            disabled={adding}
            onClick={() =>
              missing.length > ADD_REST_ASKS
                ? setAsking(true)
                : startAdding(async () => {
                    const { error } = await addRest();
                    if (error) showNote({ text: error });
                  })
            }
          >
            <svg aria-hidden viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
              <path d="M12 5v14M5 12h14" />
            </svg>
            {adding ? "Adding…" : label}
          </Button>
        ))}

      {space.tiles.length > 0 && (
        <Card className="p-card">
          <ResultList aria-label={`Books in ${name}`}>
            {space.tiles.map((tile) => {
              const book = tile.candidate ?? (tile.bookId ? fromHere.get(tile.bookId) : undefined);
              if (book && !(tile.bookId && tile.status === "finished")) {
                return <CandidateRow key={candidateKey(book)} book={book} title={numberedTitle(tile)} line={tile.year ? String(tile.year) : ""} candidates={candidates} />;
              }
              return <LibraryRow key={tile.key} bookId={tile.bookId!} title={tile.title} shownTitle={numberedTitle(tile)} authors={tile.authors} coverUrl={tile.coverUrl} line={yours(tile)} />;
            })}
          </ResultList>
        </Card>
      )}
      <div aria-live="polite" className="contents">
        {(loading || failed || space.tiles.length === 0) && (
          <p className="text-sm text-ink-muted">
            {loading ? (space.tiles.length ? "Loading the rest of the series…" : "Loading the series…") : failed ? "Couldn't load the whole series. Try again in a moment." : "No books found."}
          </p>
        )}
      </div>
    </>
  );
}

const yours = (tile: AuthorTile) => [tile.year, tile.status && LIBRARY_STATUS_LABELS[tile.status]].filter(Boolean).join(" · ");

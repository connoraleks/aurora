import type { Metadata } from "next";
import { Bookcase } from "@/components/bookcase";
import { parseView } from "@/domain/bookcase";
import { DEFAULT_ARRANGEMENT } from "@/domain/arrangement";
import { SHELF_BACKS, SHELF_EDGES, SHELF_STYLES, type ShelfBack, type ShelfEdge, type ShelfStyle } from "@/domain/shelf-look";
import type { SpinePalette } from "@/domain/spines";
import type { BookRow, ShelfEntry, ShelfStatus } from "@/lib/data";
import { SPINE_SAMPLE, SPINE_SAMPLE_SERIES } from "./sample";

export const metadata: Metadata = { title: "Spines view", robots: { index: false } };

const STACKS: Record<string, string> = { carl: "Dungeon Crawler Carl", hyperion: "Hyperion Cantos" };
const stackOf = (title: string, author: string) => (author === "Matt Dinniman" ? "carl" : title.includes("Hyperion") ? "hyperion" : null);

/**
 * A showcase of the bookcase's Spines view with sample books, for screenshots and design
 * checks without signing in: /design/spines?shelf=walnut&back=wood&edge=thin&view=covers. Some books have
 * no rating and two series are stacked, so every kind of shelf label shows.
 */
export default async function SpinesShowcase({ searchParams }: PageProps<"/design/spines">) {
  const params = await searchParams;
  const shelf = (SHELF_STYLES as readonly string[]).includes(String(params.shelf)) ? (params.shelf as ShelfStyle) : "walnut";
  const back = (SHELF_BACKS as readonly string[]).includes(String(params.back)) ? (params.back as ShelfBack) : "blur";
  const edge = (SHELF_EDGES as readonly string[]).includes(String(params.edge)) ? (params.edge as ShelfEdge) : "labels";
  const view = params.view ? parseView(params.view) : "spines";
  const palettes: Record<string, SpinePalette> = {};
  const entries = SPINE_SAMPLE.map(([status, cover, title, author, pages, genre, base, accent, ink], i) => {
    const cover_url = `https://covers.openlibrary.org/b/id/${cover}-L.jpg`;
    palettes[cover_url] = { base, accent, ink };
    const [series_name, series_position] = SPINE_SAMPLE_SERIES[title] ?? [null, null];
    const book: BookRow = { series_name, series_position, id: `sample-${i}`, title, subtitle: null, authors: [author], cover_url, published_year: null, page_count: pages, subjects: [genre] };
    const entry: ShelfEntry & { book: BookRow } = {
      id: `entry-${i}`,
      book_id: book.id,
      status: status as ShelfStatus,
      format: null,
      total_pages: null,
      total_seconds: null,
      progress_percent: status === "reading" ? 20 + ((i * 37) % 60) : status === "finished" ? 100 : 0,
      spoiler_shield: false,
      started_on: null,
      finished_on: status === "finished" ? `${i % 3 === 0 ? 2025 : 2026}-0${1 + (i % 9)}-1${i % 9}` : null,
      updated_at: "2026-12-01T00:00:00Z",
      rating: status === "finished" && i % 6 !== 3 ? 6 + (i % 5) : null,
      stack_id: status === "finished" ? stackOf(title, author) : null,
      review: null,
      review_has_spoilers: false,
      moods: [],
      pace: null,
      cover_url: null,
      book,
    };
    return entry;
  });
  return (
    <main className="mx-auto w-full max-w-6xl px-4 py-8 sm:px-6">
      <h1 className="mb-6 font-display text-3xl font-semibold tracking-tight text-ink">Your books</h1>
      <Bookcase
        entries={entries}
        collections={[]}
        base="/design/spines"
        view={view}
        sort="recent"
        shelfId={null}
        arrangement={{ ...DEFAULT_ARRANGEMENT, by: "year" }}
        shelfLook={{ shelf, back, edge, keepsakes: ["plant", "mug"], spots: {} }}
        palettes={palettes}
        stacks={STACKS}
      />
    </main>
  );
}

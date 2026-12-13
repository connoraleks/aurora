import { SuggestionRowView } from "@/components/suggestion-card";
import { loadMoreLike, loadOpenRounds } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * "More like this" and "More by <author>" at the foot of a book's page: books that share
 * what this one is about (Open Library's specific subjects), then the author's best.
 * The iPhone app's book page shows the same rows (MoreLikeBookSection).
 */
export async function MoreLikeBook({ book }: { book: { id: string; title: string; authors: string[] } }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const [rows, rounds] = await Promise.all([
    loadMoreLike(supabase, viewer.id, { bookId: book.id, title: book.title, authors: book.authors }),
    loadOpenRounds(supabase),
  ]);
  if (rows.length === 0) return null;
  return (
    <div id="more-like" className="mt-12 flex scroll-mt-24 flex-col gap-10">
      {rows.map((row, i) => (
        <SuggestionRowView
          key={row.title}
          row={i === 0 && !row.title.startsWith("More by") ? { ...row, title: "More like this" } : row}
          rounds={rounds}
        />
      ))}
    </div>
  );
}

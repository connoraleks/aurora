import Link from "next/link";
import { ACHIEVEMENTS } from "@/domain/achievements";
import { CHEER_EMOJI, cheerNames, groupCheers } from "@/domain/social";
import type { CheerReceived } from "@/lib/data";
import { AchievementStamp } from "./achievement-stamp";
import { BookCover } from "./ui/book-cover";
import { SectionCard } from "./ui/section-card";

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric" });

/** Groups shown before "Show more". */
const SHOWN = 6;

/**
 * Social → Friends: who cheered your reading lately, one line per thing cheered, cleared or not.
 * Home's cheers line and the cheer notifications open it (/friends#cheers). Same as
 * CheersForYouCard in the iPhone app.
 */
export function CheersForYou({ cheers, myUsername }: { cheers: CheerReceived[]; myUsername: string | null }) {
  const groups = groupCheers(cheers);
  if (groups.length === 0) return null;
  const row = (g: (typeof groups)[number]) => {
    const c = g.latest;
    const book = c.event?.book;
    const achievement = c.achievement ? ACHIEVEMENTS[c.achievement.key] : null;
    const names = cheerNames(g.people.map((p) => p.display_name.split(" ")[0]));
    return (
      <li key={g.key} className="flex items-start gap-3 py-2.5 text-sm first:pt-0 last:pb-0">
        {book ? (
          <Link href={`/books/${book.id}`} className="shrink-0" tabIndex={-1} aria-hidden>
            <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-8" />
          </Link>
        ) : (
          <span className="shrink-0" aria-hidden>
            <AchievementStamp glyph={achievement?.glyph ?? "✦"} tone="gold" size={32} />
          </span>
        )}
        <span className="flex min-w-0 flex-1 flex-col gap-1">
          <span>
            {g.people.length <= 2 ? (
              g.people.map((p, i) => (
                <span key={p.id}>
                  {i > 0 && " and "}
                  <Link href={`/people/${p.username}`} className="font-semibold text-ink hover:text-accent">
                    {p.display_name.split(" ")[0]}
                  </Link>
                </span>
              ))
            ) : (
              <span className="font-semibold text-ink" title={g.people.map((p) => p.display_name).join(", ")}>
                {names}
              </span>
            )}{" "}
            <span className="text-ink-muted">cheered your</span>{" "}
            {book ? (
              <>
                <span className="text-ink-muted">{(c.event?.percent ?? 0) >= 100 ? "finish of" : "progress in"}</span>{" "}
                <Link href={`/books/${book.id}`} className="font-medium text-ink hover:text-accent">
                  {book.title}
                </Link>
              </>
            ) : achievement ? (
              <>
                <Link
                  href={myUsername ? `/people/${myUsername}` : "/stats"}
                  className="font-medium text-ink hover:text-accent"
                >
                  {achievement.name}
                </Link>{" "}
                <span className="text-ink-muted">stamp</span>
              </>
            ) : (
              <span className="text-ink-muted">reading</span>
            )}
          </span>
          <span className="text-xs text-ink-faint">
            <span aria-label={`${g.emojis.length} kinds of cheer`}>
              {g.emojis.map((e) => CHEER_EMOJI[e]).join(" ")}
            </span>
            {" · "}
            <time dateTime={c.created_at}>{when.format(new Date(c.created_at))}</time>
          </span>
        </span>
      </li>
    );
  };
  const shown = groups.slice(0, SHOWN);
  const more = groups.slice(SHOWN);
  return (
    <SectionCard
      id="cheers"
      title="Cheers for you"
      aside={<span className="text-xs text-ink-faint">Last 90 days</span>}
    >
      <ul className="flex flex-col divide-y divide-line">{shown.map(row)}</ul>
      {more.length > 0 && (
        <details className="group border-t border-line pt-3">
          <summary className="flex cursor-pointer list-none items-center justify-center gap-1 text-sm font-medium text-ink-muted hover:text-ink [&::-webkit-details-marker]:hidden">
            <span className="group-open:hidden">Show {more.length} more</span>
            <span className="hidden group-open:inline">Show less</span>
          </summary>
          <ul className="flex flex-col divide-y divide-line pt-3">{more.map(row)}</ul>
        </details>
      )}
    </SectionCard>
  );
}

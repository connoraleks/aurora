import { ACHIEVEMENTS } from "@/domain/achievements";
import { reviewPart } from "@/domain/reviews";
import { shelfPath } from "@/domain/shelves";
import { CHEER_EMOJI, cheerNames, cheerPlace, type CheerGroup } from "@/domain/social";
import type { CheerReceived } from "@/lib/data";
import { AchievementStamp } from "./achievement-stamp";
import { BookCoverLink } from "./book-links";
import { FeedLink, FeedRow, FeedTime } from "./feed-row";
import { firstName } from "@/domain/words";

/**
 * "Gavin and Ana cheered your progress in Dune" (or "your review of Dune", "your shelf Cozy fantasy") in Social's Friend
 * activity, one row per thing cheered, with the kinds given and when. Home's cheers line and the cheer notifications lead
 * here (/friends#activity). Same as CheerActivityRow in the iPhone app.
 */
export function CheerFeedRow({
  group,
  myUsername,
  time,
}: {
  group: CheerGroup<CheerReceived>;
  myUsername: string | null;
  time: string;
}) {
  const c = group.latest;
  const book = c.event?.book ?? c.copy?.book;
  // A cheer on a review opens it, with the replies under it.
  const subjectHref = c.copy ? `/reviews/${c.copy.id}` : book ? `/books/${book.id}` : null;
  const what = c.copy ? `${reviewPart(c.copy)} of` : (c.event?.percent ?? 0) >= 100 ? "finish of" : "progress in";
  const achievement = c.achievement ? ACHIEVEMENTS[c.achievement.key] : null;
  const place = cheerPlace(c);
  return (
    // data-cheer-row: where a cheer notification lands (CheerFocus), lit for a moment.
    <FeedRow
      data-cheer-row
      className="transition-[background-color,box-shadow] duration-700 data-[lit]:rounded-xl data-[lit]:bg-accent-soft data-[lit]:shadow-[0_0_0_8px_var(--accent-soft)]"
      picture={
        book ? (
          <BookCoverLink book={book} className="w-10" />
        ) : (
          <span className="grid w-10 shrink-0 place-items-center" aria-hidden>
            {c.shelf ? <ShelfGlyph /> : <AchievementStamp glyph={achievement?.glyph ?? "✦"} tone="gold" size={32} />}
          </span>
        )
      }
    >
      <span>
        {group.people.length <= 2 ? (
          group.people.map((p, i) => (
            <span key={p.id}>
              {i > 0 && " and "}
              <FeedLink href={`/people/${p.username}`}>{firstName(p.display_name)}</FeedLink>
            </span>
          ))
        ) : (
          <span className="font-semibold text-ink" title={group.people.map((p) => p.display_name).join(", ")}>
            {cheerNames(group.people.map((p) => firstName(p.display_name)))}
          </span>
        )}{" "}
        <span className="text-ink-muted">cheered your</span>{" "}
        {book ? (
          <>
            <span className="text-ink-muted">{what}</span>{" "}
            <FeedLink href={subjectHref ?? `/books/${book.id}`}>{book.title}</FeedLink>
          </>
        ) : c.shelf ? (
          <>
            <span className="text-ink-muted">shelf</span>{" "}
            <FeedLink href={shelfPath(c.shelf.id)}>{c.shelf.name}</FeedLink>
          </>
        ) : achievement ? (
          <>
            <FeedLink href={myUsername ? `/people/${myUsername}` : "/stats"}>{achievement.name}</FeedLink>{" "}
            <span className="text-ink-muted">stamp</span>
          </>
        ) : (
          <span className="text-ink-muted">reading</span>
        )}
      </span>
      <span className="text-xs text-ink-faint">
        <span aria-label={group.emojis.map((e) => e).join(", ")}>
          {group.emojis.map((e) => CHEER_EMOJI[e]).join(" ")}
        </span>
        {place && ` · ${place}`}
        {" · "}
        <FeedTime at={c.created_at} time={time} />
      </span>
    </FeedRow>
  );
}

/** Three spines on a board, where a cheered book's cover would stand. */
function ShelfGlyph() {
  return (
    <svg viewBox="0 0 32 32" className="size-8 text-accent" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
      <path d="M5 26h22M9 22V8h4v14M13 22V6h4v16M19.5 22l-2.2-12.5 3.9-.7 2.2 12.5" />
    </svg>
  );
}

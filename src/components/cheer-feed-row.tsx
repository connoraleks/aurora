import Link from "next/link";
import { ACHIEVEMENTS } from "@/domain/achievements";
import { reviewPart } from "@/domain/reviews";
import { CHEER_EMOJI, cheerNames, cheerPlace, type CheerGroup } from "@/domain/social";
import type { CheerReceived } from "@/lib/data";
import { AchievementStamp } from "./achievement-stamp";
import { BookCover } from "./ui/book-cover";
import { BookMenu } from "@/components/book-menu";
import { firstName } from "@/domain/words";

/**
 * "Gavin and Ana cheered your progress in Dune" (or "your review of Dune") in Social's Friend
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
    <li
      data-cheer-row
      className="flex items-start gap-3 py-3 text-sm transition-[background-color,box-shadow] duration-700 data-[lit]:rounded-xl data-[lit]:bg-accent-soft data-[lit]:shadow-[0_0_0_8px_var(--accent-soft)]"
    >
      {book ? (
        <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
          <Link href={`/books/${book.id}`} className="block" tabIndex={-1} aria-hidden>
            <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-10" />
          </Link>
        </BookMenu>
      ) : (
        <span className="grid w-10 shrink-0 place-items-center" aria-hidden>
          <AchievementStamp glyph={achievement?.glyph ?? "✦"} tone="gold" size={32} />
        </span>
      )}
      <span className="flex min-w-0 flex-1 flex-col gap-1">
        <span>
          {group.people.length <= 2 ? (
            group.people.map((p, i) => (
              <span key={p.id}>
                {i > 0 && " and "}
                <Link href={`/people/${p.username}`} className="font-semibold text-ink hover:text-accent">
                  {firstName(p.display_name)}
                </Link>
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
              <Link href={subjectHref ?? `/books/${book.id}`} className="font-semibold text-ink hover:text-accent">
                {book.title}
              </Link>
            </>
          ) : achievement ? (
            <>
              <Link
                href={myUsername ? `/people/${myUsername}` : "/stats"}
                className="font-semibold text-ink hover:text-accent"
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
          <span aria-label={group.emojis.map((e) => e).join(", ")}>
            {group.emojis.map((e) => CHEER_EMOJI[e]).join(" ")}
          </span>
          {place && ` · ${place}`}
          {" · "}
          <time dateTime={c.created_at}>{time}</time>
        </span>
      </span>
    </li>
  );
}

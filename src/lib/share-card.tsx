import "server-only";

import type { ReactNode } from "react";
import { ImageResponse } from "next/og";
import { QUOTE_CARD_SIZES, type QuoteCardShape, type QuoteCardTheme } from "@/domain/quote-card";
import {
  LIBRARY_CARD_COVERS,
  LIBRARY_CARD_EYEBROW,
  STREAK_LABEL,
  YEAR_COVERS,
  clubPickEyebrow,
  clubPickFacts,
  finishedEyebrow,
  finishedFacts,
  libraryCardAddress,
  libraryCardFacts,
  libraryCardShelfLabel,
  libraryCardTitle,
  portraitCardLine,
  ratingStars,
  streakFacts,
  yearFacts,
  yearLabel,
  type BookCover,
  type ClubPickCardData,
  type FinishedCardData,
  type LibraryCardData,
  type PortraitCardData,
  type StreakCardData,
  type YearCardData,
} from "@/domain/share-card";
import { BOOKPLATE_PAPER, INK_COLORS, type Bookplate } from "@/domain/bookplate";
import { clubFinishAverage, clubFinishEyebrow, clubFinishNext, clubFinishVerdict, dotSize, ratingDots, type ClubFinishCardData } from "@/domain/club-finish";
import { type ClubShowingCardData } from "@/domain/club-showing";
import { cardTheme, type CardTheme } from "@/domain/card-theme";
import { clubInk } from "@/domain/club-look";
import { clubTheme, type ClubCardData } from "@/domain/club-room";
import { WRAP_COVERS, WRAP_EYEBROW, wrapMonthTitle, wrapTile, type MonthWrapData, type WrapStat, type WrapTile } from "@/domain/month-wrap";
import { votesLabel, type PickVoteCardData } from "@/domain/pick-vote";
import type { PageTheme } from "@/domain/profile-space";
import { formatCount } from "@/domain/stats";
import { CARD_LOOKS, CardBookplate, CardBrand, CoverTile, STAR_PATH, Star, cardFonts, clip, loadCover, type CardLook } from "@/lib/card-art";
import { isReadingPicture, renderReadingPicture, type ReadingPictureInput } from "@/lib/reading-pictures";

/**
 * Draws the reading-moment pictures (src/domain/share-card.ts holds their wording): a finished
 * book, a streak, a club's pick, a club's finish, a year in books, a month in books, a reader portrait, a library card and a vote on what to read next, square or tall, Night
 * or Paper. Each carries bookworms.live and never the reader's name; a reader with a bookplate
 * has it stamped beside the address. The library card is the exception: it is a picture of the
 * reader's own page, so it carries their name and their page's address unless they switch the
 * name off, and their bookplate sits large at its head. It is also the one drawn in the
 * reader's own theme (src/domain/card-theme.ts), front and back.
 */

export type ShareCardInput =
  | { kind: "finished"; data: FinishedCardData }
  | { kind: "streak"; data: StreakCardData }
  | { kind: "club_pick"; data: ClubPickCardData }
  | { kind: "club_finish"; data: ClubFinishCardData }
  | { kind: "year"; data: YearCardData }
  /** The monthly wrap: `show` is the numbers the reader picked, `covers` whether the month's covers go along the bottom. */
  | { kind: "month"; data: MonthWrapData; show: WrapStat[]; covers: boolean }
  | { kind: "portrait"; data: PortraitCardData }
  /** `named`: the reader's name, handle and page address are drawn. `theme`: their page's theme, whose colors the card takes. */
  | { kind: "library_card"; data: LibraryCardData; named: boolean; theme?: PageTheme | null }
  /** Its address is the vote's, to be typed off the picture. */
  | { kind: "pick_vote"; data: PickVoteCardData }
  | { kind: "club_showing"; data: ClubShowingCardData }
  /** Drawn in the club's own color, its emblem's ink, like its page. */
  | { kind: "club_card"; data: ClubCardData }
  /** Drawn as things, with their own walls and shelves: src/lib/reading-pictures.tsx. */
  | ReadingPictureInput;

interface Frame {
  look: CardLook;
  tall: boolean;
  width: number;
}

const GRADIENT = "linear-gradient(135deg, #e8a44a, #d9645a 52%, #7b5ea7)";

/**
 * Words filled with the gradient. The color only paints inside the text's own box, and these
 * sizes sit in tight lines with tight letters, so a g or a y lost its tail and a number's last
 * digit its edge. The box is made bigger and pulled back by the same amount: nothing moves.
 */
function gradientText(size: number, { marginTop = 0 }: { marginTop?: number } = {}) {
  const below = Math.round(size * 0.24);
  const beside = Math.round(size * 0.08);
  return {
    display: "flex",
    fontSize: size,
    fontWeight: 600,
    marginTop,
    paddingBottom: below,
    marginBottom: -below,
    paddingLeft: beside,
    marginLeft: -beside,
    paddingRight: beside,
    marginRight: -beside,
    backgroundImage: GRADIENT,
    backgroundClip: "text",
    color: "transparent",
  } as const;
}

function Eyebrow({ frame, children }: { frame: Frame; children: ReactNode }) {
  return (
    <div style={{ display: "flex", fontSize: frame.tall ? 40 : 34, fontWeight: 600, letterSpacing: "0.06em", color: frame.look.mark }}>
      {typeof children === "string" ? children.toUpperCase() : children}
    </div>
  );
}

function Facts({ frame, facts, center = false }: { frame: Frame; facts: string[]; center?: boolean }) {
  if (!facts.length) return null;
  return (
    <div style={{ display: "flex", flexDirection: "column", alignItems: center ? "center" : "flex-start", marginTop: frame.tall ? 40 : 28 }}>
      {facts.map((fact) => (
        <div key={fact} style={{ display: "flex", fontSize: frame.tall ? 38 : 32, lineHeight: 1.35, color: frame.look.soft, textAlign: center ? "center" : "left" }}>
          {fact}
        </div>
      ))}
    </div>
  );
}

function Stars({ rating, size, look, center = false }: { rating: number | null; size: number; look: CardLook; center?: boolean }) {
  const stars = ratingStars(rating);
  if (!stars) return null;
  return (
    <div style={{ display: "flex", marginTop: Math.round(size * 0.6), justifyContent: center ? "center" : "flex-start" }}>
      {[0, 1, 2, 3, 4].map((i) => (
        <Star key={i} size={size} fill={Math.max(0, Math.min(1, stars - i))} look={look} />
      ))}
    </div>
  );
}

/** The cover, or a plain book shape with the title on it when there's no picture to fetch. */
function Cover({ src, title, width, look }: { src: string | null; title: string; width: number; look: CardLook }) {
  const height = Math.round(width * 1.5);
  const radius = Math.round(width / 18);
  if (src) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- drawn into a picture, not a page
      <img
        src={src}
        alt=""
        width={width}
        height={height}
        style={{ objectFit: "cover", borderRadius: radius, border: `1px solid ${look.edge}`, boxShadow: "0 24px 60px rgba(0,0,0,0.35)" }}
      />
    );
  }
  return (
    <div
      style={{
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        width,
        height,
        padding: Math.round(width / 10),
        borderRadius: radius,
        border: `1px solid ${look.edge}`,
        backgroundColor: look.well,
        fontSize: Math.max(18, Math.round(width / 9)),
        fontWeight: 600,
        lineHeight: 1.2,
        textAlign: "center",
        color: look.soft,
      }}
    >
      {clip(title, 60)}
    </div>
  );
}

/** Title size by length, so a long title wraps to a few lines instead of off the card. */
function titleSize(title: string, tall: boolean): number {
  const base = tall ? 72 : 60;
  if (title.length <= 22) return base;
  if (title.length <= 44) return base - 10;
  return base - 18;
}

/** A book's title, author, stars and facts beside (square) or under (tall) its cover. */
function BookBlock({
  frame,
  title,
  author,
  cover,
  rating = null,
  facts,
}: {
  frame: Frame;
  title: string;
  author: string | null;
  cover: string | null;
  rating?: number | null;
  facts: string[];
}) {
  const shownTitle = clip(title.trim(), 90);
  const text = (
    <div style={{ display: "flex", flexDirection: "column", ...(frame.tall ? {} : { flex: 1 }), alignItems: frame.tall ? "center" : "flex-start" }}>
      <div
        style={{
          display: "flex",
          fontSize: titleSize(shownTitle, frame.tall),
          fontWeight: 600,
          lineHeight: 1.1,
          letterSpacing: "-0.01em",
          color: frame.look.ink,
          textAlign: frame.tall ? "center" : "left",
        }}
      >
        {shownTitle}
      </div>
      {author && <div style={{ display: "flex", marginTop: 14, fontSize: frame.tall ? 40 : 34, color: frame.look.soft }}>{clip(author.trim(), 48)}</div>}
      <Stars rating={rating} size={frame.tall ? 56 : 46} look={frame.look} center={frame.tall} />
      <Facts frame={frame} facts={facts} center={frame.tall} />
    </div>
  );
  if (frame.tall) {
    return (
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center" }}>
        <Cover src={cover} title={title} width={420} look={frame.look} />
        <div style={{ display: "flex", height: 56 }} />
        {text}
      </div>
    );
  }
  return (
    <div style={{ display: "flex", alignItems: "center" }}>
      <Cover src={cover} title={title} width={330} look={frame.look} />
      <div style={{ display: "flex", width: 56 }} />
      {text}
    </div>
  );
}

/**
 * The picture above the brand line. Satori lays a fragment out as one row, so every card's
 * parts sit in this column instead.
 */
function Body({ frame, children }: { frame: Frame; children: ReactNode }) {
  return (
    <div
      style={{
        display: "flex",
        flex: 1,
        flexDirection: "column",
        justifyContent: "space-between",
        alignItems: frame.tall ? "center" : "stretch",
        width: "100%",
        paddingBottom: frame.tall ? 64 : 48,
      }}
    >
      {children}
    </div>
  );
}

function Finished({ frame, data, cover }: { frame: Frame; data: FinishedCardData; cover: string | null }) {
  return (
    <Body frame={frame}>
      <Eyebrow frame={frame}>{finishedEyebrow(data)}</Eyebrow>
      <BookBlock frame={frame} title={data.title} author={data.author} cover={cover} rating={data.rating} facts={finishedFacts(data)} />
    </Body>
  );
}

function ClubPick({ frame, data, cover }: { frame: Frame; data: ClubPickCardData; cover: string | null }) {
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start" }}>
        <Eyebrow frame={frame}>{clubPickEyebrow(data.status)}</Eyebrow>
        <div style={{ display: "flex", marginTop: 12, fontSize: frame.tall ? 48 : 40, fontWeight: 600, color: frame.look.soft, textAlign: frame.tall ? "center" : "left" }}>
          {clip(data.clubName.trim(), 40)}
        </div>
        {data.look?.motto ? (
          // The motto, printed like a label: the plate's paper with the club's ink on it.
          <div
            style={{
              display: "flex",
              marginTop: 16,
              padding: frame.tall ? "10px 28px" : "8px 24px",
              borderRadius: 999,
              fontSize: frame.tall ? 34 : 28,
              fontWeight: 600,
              backgroundColor: BOOKPLATE_PAPER,
              color: INK_COLORS[clubInk(data.look)],
              textAlign: frame.tall ? "center" : "left",
            }}
          >
            {data.look.motto}
          </div>
        ) : null}
      </div>
      <BookBlock frame={frame} title={data.title} author={data.author} cover={cover} facts={clubPickFacts(data)} />
    </Body>
  );
}

/** Low ratings cool, high ones warm, so a club that split shows it at a glance. */
const DOT_COLORS = ["#6b7fb0", "#7b5ea7", "#a35d8b", "#d9645a", "#e08452", "#e8a44a"];

/** The club's ratings over a line of five stars: a dot for each, the same rating piled up. */
function RatingLine({ frame, ratings, width, height }: { frame: Frame; ratings: readonly number[]; width: number; height: number }) {
  const dots = ratingDots(ratings);
  const stars = 46;
  const line = height - stars - 34;
  const size = dotSize(dots, { most: frame.tall ? 84 : 72, height: line - 8 });
  const edge = frame.tall ? 48 : 42;
  // Half a star to five stars, so a half has a place of its own at the near end.
  const at = (rating: number) => edge + ((rating - 1) / 9) * (width - edge * 2);
  return (
    <div style={{ display: "flex", position: "relative", width, height }}>
      <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} style={{ position: "absolute", left: 0, top: 0 }}>
        <rect x={0} y={line} width={width} height={6} rx={3} fill={frame.look.mark} opacity={0.55} />
        {dots.map(({ rating, level }, i) => (
          <circle key={i} cx={at(rating)} cy={line - 6 - size * (level + 0.5)} r={size / 2 - 3} fill={DOT_COLORS[Math.round(((rating - 1) / 9) * (DOT_COLORS.length - 1))]} />
        ))}
        {[1, 2, 3, 4, 5].map((n) => (
          <path key={n} d={STAR_PATH} fill={frame.look.mark} transform={`translate(${at(n * 2) + 2} ${line + 26}) scale(${34 / 24})`} />
        ))}
      </svg>
      {[1, 2, 3, 4, 5].map((n) => (
        <div key={n} style={{ display: "flex", position: "absolute", left: at(n * 2) - 34, top: line + 20, width: 30, justifyContent: "flex-end", fontSize: 34, fontWeight: 600, color: frame.look.ink }}>
          {n}
        </div>
      ))}
    </div>
  );
}

function ClubFinish({ frame, data, cover }: { frame: Frame; data: ClubFinishCardData; cover: string | null }) {
  const { tall, look } = frame;
  const inner = frame.width - 96 * 2;
  const title = clip(data.title.trim(), 70);
  const average = clubFinishAverage(data.ratings);
  const words = (
    <div style={{ display: "flex", flexDirection: "column", ...(tall ? { width: inner } : { flex: 1 }), alignItems: tall ? "center" : "flex-start" }}>
      <div style={{ display: "flex", fontSize: tall ? 40 : 34, lineHeight: 1.2, fontWeight: 600, color: look.mark, textAlign: tall ? "center" : "left" }}>{clip(clubFinishEyebrow(data), 60)}</div>
      <div style={{ display: "flex", marginTop: 10, fontSize: titleSize(title, tall), fontWeight: 600, lineHeight: 1.08, letterSpacing: "-0.01em", color: look.ink, textAlign: tall ? "center" : "left" }}>{title}</div>
      {data.author && <div style={{ display: "flex", marginTop: 12, fontSize: tall ? 38 : 32, color: look.soft }}>{clip(data.author.trim(), 40)}</div>}
    </div>
  );
  const picture = <Cover src={cover} title={data.title} width={tall ? 330 : 210} look={look} />;
  return (
    <Body frame={frame}>
      {tall ? (
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center" }}>
          {words}
          <div style={{ display: "flex", height: 44 }} />
          {picture}
        </div>
      ) : (
        <div style={{ display: "flex", alignItems: "center" }}>
          {picture}
          <div style={{ display: "flex", width: 48 }} />
          {words}
        </div>
      )}
      <RatingLine frame={frame} ratings={data.ratings} width={inner} height={tall ? 400 : 310} />
      <div style={{ display: "flex", flexDirection: "column", alignItems: tall ? "center" : "flex-start" }}>
        <div style={{ display: "flex", fontSize: tall ? 52 : 46, fontWeight: 600, letterSpacing: "-0.01em", color: look.ink }}>{clubFinishVerdict(data.ratings)}</div>
        <div style={{ display: "flex", marginTop: 6, fontSize: tall ? 38 : 32, color: look.soft }}>{`${average.amount} ${average.label}`}</div>
        {data.next && <div style={{ display: "flex", marginTop: 6, fontSize: tall ? 38 : 32, color: look.soft }}>{`${clubFinishNext(data.next)}: ${clip(data.next.title.trim(), 40)}`}</div>}
      </div>
    </Body>
  );
}

function Streak({ frame, data }: { frame: Frame; data: StreakCardData }) {
  const cell = frame.tall ? 96 : 52;
  const count = formatCount(data.current);
  // On a square the number shares its line with the days, so a longer streak is drawn smaller.
  const size = frame.tall ? 360 : count.length <= 2 ? 280 : count.length === 3 ? 236 : 156;
  const gap = frame.tall ? 18 : 12;
  const weeks = Array.from({ length: data.strip.length / 7 }, (_, w) => data.strip.slice(w * 7, w * 7 + 7));
  const last = data.strip.length - 1;
  return (
    <Body frame={frame}>
      <Eyebrow frame={frame}>Reading streak</Eyebrow>
      <div style={{ display: "flex", flexDirection: frame.tall ? "column" : "row", alignItems: "center" }}>
        <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start", ...(frame.tall ? {} : { flex: 1 }) }}>
          <div
            style={{
              ...gradientText(size),
              lineHeight: 0.9,
              letterSpacing: "-0.04em",
            }}
          >
            {count}
          </div>
          <div style={{ display: "flex", marginTop: 16, fontSize: frame.tall ? 56 : 42, fontWeight: 600, color: frame.look.ink }}>{STREAK_LABEL}</div>
          <Facts frame={frame} facts={streakFacts(data)} center={frame.tall} />
        </div>
        {frame.tall && <div style={{ display: "flex", height: 80 }} />}
        <div style={{ display: "flex", flexDirection: "column" }}>
          {weeks.map((week, w) => (
            <div key={w} style={{ display: "flex", marginTop: w ? gap : 0 }}>
              {week.map((read, d) => {
                const i = w * 7 + d;
                return (
                  <div
                    key={d}
                    style={{
                      display: "flex",
                      width: cell,
                      height: cell,
                      marginLeft: d ? gap : 0,
                      borderRadius: Math.round(cell / 4),
                      ...(read ? { backgroundImage: GRADIENT } : { backgroundColor: frame.look.well }),
                      // Today, still open: a ring where the next square goes.
                      ...(i === last && !read ? { border: `3px dashed ${frame.look.mark}` } : {}),
                    }}
                  />
                );
              })}
            </div>
          ))}
        </div>
      </div>
    </Body>
  );
}

function Year({ frame, data, covers }: { frame: Frame; data: YearCardData; covers: DrawnCover[] }) {
  const perRow = frame.tall ? 5 : 6;
  const gap = frame.tall ? 18 : 14;
  const width = Math.floor((frame.width - 96 * 2 - gap * (perRow - 1)) / perRow);
  const rows = Array.from({ length: Math.ceil(covers.length / perRow) }, (_, r) => covers.slice(r * perRow, r * perRow + perRow));
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: frame.tall ? "column" : "row", alignItems: frame.tall ? "center" : "flex-end", justifyContent: "space-between" }}>
        <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start" }}>
          <Eyebrow frame={frame}>{`My ${data.year} in books`}</Eyebrow>
          <div
            style={{
              ...gradientText(frame.tall ? 300 : 220, { marginTop: 8 }),
              lineHeight: 0.95,
              letterSpacing: "-0.04em",
            }}
          >
            {formatCount(data.books)}
          </div>
          <div style={{ display: "flex", marginTop: 8, fontSize: frame.tall ? 56 : 44, fontWeight: 600, color: frame.look.ink }}>{yearLabel(data)}</div>
        </div>
        <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-end", ...(frame.tall ? {} : { maxWidth: 470 }) }}>
          {yearFacts(data).map((fact) => (
            <div
              key={fact}
              style={{ display: "flex", fontSize: frame.tall ? 38 : 30, lineHeight: 1.4, color: frame.look.soft, textAlign: frame.tall ? "center" : "right", marginTop: frame.tall ? 0 : 4 }}
            >
              {fact}
            </div>
          ))}
        </div>
      </div>
      {rows.length > 0 && (
        <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start" }}>
          {rows.map((row, r) => (
            <div key={r} style={{ display: "flex", marginTop: r ? gap : 0 }}>
              {row.map((cover, i) => (
                <CoverTile key={i} look={frame.look} src={cover.src} title={cover.title} width={width} marginLeft={i ? gap : 0} />
              ))}
            </div>
          ))}
        </div>
      )}
    </Body>
  );
}

/**
 * The monthly wrap: the month's name, the numbers the reader picked (one on its own is drawn
 * big, more sit two to a row), the top rated book when picked, and the month's covers.
 */
function Month({ frame, data, show, covers }: { frame: Frame; data: MonthWrapData; show: WrapStat[]; covers: DrawnCover[] }) {
  const tiles = show.filter((s) => s !== "top_rated").flatMap((s) => wrapTile(data, s) ?? []);
  const top = show.includes("top_rated") ? data.topRated : null;
  const inner = frame.width - 96 * 2;
  const gap = frame.tall ? 36 : 28;
  const column = Math.floor((inner - gap) / 2);
  const solo = tiles.length === 1;
  // Two numbers with nothing under them have room to be bigger; so does the top book alone.
  const roomy = tiles.length === 2 && !top;
  const size = roomy ? (frame.tall ? 150 : 132) : frame.tall ? 120 : 92;
  const topAlone = tiles.length === 0;
  const align = frame.tall ? "center" : "flex-start";
  const number = (tile: WrapTile, size: number) => (
    <div
      style={{
        ...gradientText(size),
        lineHeight: 1,
        letterSpacing: "-0.03em",
      }}
    >
      {tile.value}
    </div>
  );
  const rows = solo ? [] : Array.from({ length: Math.ceil(tiles.length / 2) }, (_, r) => tiles.slice(r * 2, r * 2 + 2));
  const perRow = WRAP_COVERS[frame.tall ? "tall" : "square"];
  const coverGap = frame.tall ? 18 : 14;
  const coverWidth = Math.floor((inner - coverGap * (perRow - 1)) / perRow);
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: "column", alignItems: align, width: inner }}>
        <Eyebrow frame={frame}>{WRAP_EYEBROW}</Eyebrow>
        <div style={{ display: "flex", marginTop: 8, fontSize: frame.tall ? 112 : 100, fontWeight: 600, lineHeight: 1.05, letterSpacing: "-0.02em", color: frame.look.ink }}>
          {wrapMonthTitle(data.month)}
        </div>
      </div>
      {solo && (
        <div style={{ display: "flex", flexDirection: "column", alignItems: align, width: inner }}>
          {number(tiles[0], frame.tall ? 280 : 210)}
          <div style={{ display: "flex", marginTop: 8, fontSize: frame.tall ? 56 : 44, fontWeight: 600, color: frame.look.ink }}>{tiles[0].label}</div>
        </div>
      )}
      {rows.length > 0 && (
        <div style={{ display: "flex", flexDirection: "column", width: inner }}>
          {rows.map((row, r) => (
            <div key={r} style={{ display: "flex", justifyContent: frame.tall ? "center" : "flex-start", marginTop: r ? (frame.tall ? 44 : 28) : 0 }}>
              {row.map((tile, i) => (
                <div key={tile.stat} style={{ display: "flex", flexDirection: "column", alignItems: align, width: column, marginLeft: i ? gap : 0 }}>
                  {number(tile, size)}
                  <div style={{ display: "flex", marginTop: 6, fontSize: roomy ? (frame.tall ? 44 : 36) : frame.tall ? 38 : 30, color: frame.look.soft, textAlign: frame.tall ? "center" : "left" }}>{tile.label}</div>
                </div>
              ))}
            </div>
          ))}
        </div>
      )}
      {top && (
        <div style={{ display: "flex", flexDirection: "column", alignItems: align, width: inner }}>
          <div style={{ display: "flex", fontSize: frame.tall ? 28 : 24, fontWeight: 600, letterSpacing: "0.08em", color: frame.look.mark }}>TOP RATED</div>
          <div
            style={{
              display: "flex",
              marginTop: topAlone ? 10 : 4,
              fontSize: topAlone ? (frame.tall ? 76 : 68) : frame.tall ? 44 : 36,
              fontWeight: 600,
              lineHeight: 1.2,
              color: frame.look.ink,
              textAlign: frame.tall ? "center" : "left",
            }}
          >
            {clip(top.title, 44)}
          </div>
          <Stars rating={top.rating} size={topAlone ? (frame.tall ? 52 : 46) : frame.tall ? 36 : 30} look={frame.look} center={frame.tall} />
        </div>
      )}
      {covers.length > 0 && (
        <div style={{ display: "flex", justifyContent: frame.tall ? "center" : "flex-start", width: inner }}>
          {covers.map((cover, i) => (
            <CoverTile key={i} look={frame.look} src={cover.src} title={cover.title} width={coverWidth} marginLeft={i ? coverGap : 0} />
          ))}
        </div>
      )}
    </Body>
  );
}

/** The headline, then what's behind it: two columns of lines on a square, one down a story. */
function Portrait({ frame, data }: { frame: Frame; data: PortraitCardData }) {
  const long = data.headline.length > 24;
  const inner = frame.width - 96 * 2;
  const gap = 40;
  const column = frame.tall ? inner : Math.floor((inner - gap) / 2);
  const fact = (f: PortraitCardData["facts"][number], first: boolean) => (
    <div
      key={f.label}
      style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start", width: column, marginTop: first ? 0 : frame.tall ? 30 : 26 }}
    >
      <div style={{ display: "flex", fontSize: frame.tall ? 28 : 24, fontWeight: 600, letterSpacing: "0.08em", color: frame.look.mark }}>{f.label.toUpperCase()}</div>
      <div style={{ display: "flex", marginTop: 4, fontSize: frame.tall ? 38 : 32, lineHeight: 1.25, color: frame.look.ink, textAlign: frame.tall ? "center" : "left" }}>
        {clip(f.value, 64)}
      </div>
    </div>
  );
  const half = Math.ceil(data.facts.length / 2);
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start", width: inner }}>
        <Eyebrow frame={frame}>My reader portrait</Eyebrow>
        <div
          style={{
            ...gradientText(frame.tall ? (long ? 96 : 124) : long ? 88 : 104, { marginTop: frame.tall ? 28 : 18 }),
            lineHeight: 1.04,
            letterSpacing: "-0.02em",
            textAlign: frame.tall ? "center" : "left",
          }}
        >
          {clip(data.headline, 48)}
        </div>
        <div style={{ display: "flex", marginTop: frame.tall ? 28 : 18, fontSize: frame.tall ? 40 : 32, color: frame.look.soft }}>{portraitCardLine(data)}</div>
      </div>
      {frame.tall ? (
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", marginTop: 48 }}>{data.facts.map((f, i) => fact(f, i === 0))}</div>
      ) : (
        <div style={{ display: "flex", width: inner, marginTop: 40 }}>
          <div style={{ display: "flex", flexDirection: "column", width: column }}>{data.facts.slice(0, half).map((f, i) => fact(f, i === 0))}</div>
          <div style={{ display: "flex", width: gap }} />
          <div style={{ display: "flex", flexDirection: "column", width: column }}>{data.facts.slice(half).map((f, i) => fact(f, i === 0))}</div>
        </div>
      )}
    </Body>
  );
}

/**
 * The library card: the reader's bookplate beside their name (or their portrait's headline on
 * a card without a name), what the app knows about them in a few lines, and their Top 8 along
 * the bottom: one row on a square, two rows of four on a tall one.
 */
function LibraryCard({ frame, data, named, covers, plate }: { frame: Frame; data: LibraryCardData; named: boolean; covers: (string | null)[]; plate: Bookplate | null }) {
  const inner = frame.width - 96 * 2;
  const title = libraryCardTitle(data, named);
  const long = title.length > 18;
  const facts = libraryCardFacts(data, named);
  // Tall: two rows of four. Square: one row of up to eight, a little larger when there are fewer.
  const perRow = frame.tall ? 4 : LIBRARY_CARD_COVERS;
  const gap = frame.tall ? 22 : 12;
  // Every favorite is drawn: its cover, or its title on a plain tile when the cover is missing or wouldn't load.
  const shelf = data.favorites.slice(0, LIBRARY_CARD_COVERS).map((book, i) => ({ title: book.title, cover: covers[i] ?? null }));
  const across = frame.tall ? perRow : Math.max(shelf.length, 1);
  const coverWidth = Math.min(frame.tall ? 170 : 150, Math.floor((inner - gap * (across - 1)) / across));
  const rows = Array.from({ length: Math.ceil(shelf.length / perRow) }, (_, r) => shelf.slice(r * perRow, r * perRow + perRow));
  const plateSize = frame.tall ? 180 : 190;
  const align = frame.tall ? "center" : "flex-start";
  const words = (
    <div style={{ display: "flex", flexDirection: "column", alignItems: align, ...(frame.tall ? { width: inner } : { flex: 1 }) }}>
      <Eyebrow frame={frame}>{LIBRARY_CARD_EYEBROW}</Eyebrow>
      <div
        style={{
          ...gradientText(frame.tall ? (long ? 92 : 120) : long ? 76 : 96, { marginTop: frame.tall ? 24 : 14 }),
          // In your theme the name is in your accent, not the brand's colors.
          ...(frame.look.accent ? { backgroundImage: `linear-gradient(${frame.look.accent}, ${frame.look.accent})` } : {}),
          lineHeight: 1.04,
          letterSpacing: "-0.02em",
          textAlign: frame.tall ? "center" : "left",
        }}
      >
        {clip(title, 40)}
      </div>
      <div style={{ display: "flex", flexDirection: "column", alignItems: align, marginTop: frame.tall ? 28 : 16 }}>
        {facts.map((fact, i) => (
          <div
            key={fact}
            style={{ display: "flex", fontSize: frame.tall ? 38 : 30, lineHeight: 1.4, color: i === 0 && named ? frame.look.ink : frame.look.soft, textAlign: frame.tall ? "center" : "left" }}
          >
            {clip(fact, 48)}
          </div>
        ))}
      </div>
    </div>
  );
  return (
    <Body frame={frame}>
      {frame.tall ? (
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", width: inner }}>
          {plate && (
            <div style={{ display: "flex", marginBottom: 36 }}>
              <CardBookplate plate={plate} size={plateSize} />
            </div>
          )}
          {words}
        </div>
      ) : (
        <div style={{ display: "flex", alignItems: "flex-start", width: inner }}>
          {words}
          {plate && (
            <div style={{ display: "flex", marginLeft: 32 }}>
              <CardBookplate plate={plate} size={plateSize} />
            </div>
          )}
        </div>
      )}
      {rows.length > 0 && (
        <div style={{ display: "flex", flexDirection: "column", alignItems: align, marginTop: frame.tall ? 48 : 28 }}>
          <div style={{ display: "flex", fontSize: frame.tall ? 28 : 24, fontWeight: 600, letterSpacing: "0.08em", color: frame.look.mark, marginBottom: frame.tall ? 20 : 14 }}>
            {libraryCardShelfLabel(shelf.length).toUpperCase()}
          </div>
          {rows.map((row, r) => (
            <div key={r} style={{ display: "flex", marginTop: r ? gap : 0 }}>
              {row.map((book, i) => (
                <CoverTile key={i} look={frame.look} src={book.cover} title={book.title} width={coverWidth} marginLeft={i ? gap : 0} />
              ))}
            </div>
          ))}
        </div>
      )}
    </Body>
  );
}

/**
 * "Help me pick": the question, then the books side by side (two by two on a tall one when there
 * are more than two). Once it's over each has its count and the ones that lost step back.
 */
function PickVoteCard({ frame, data, covers }: { frame: Frame; data: PickVoteCardData; covers: (string | null)[] }) {
  const inner = frame.width - 96 * 2;
  const gap = frame.tall ? 40 : 28;
  const books = data.books.map((book, i) => ({ ...book, cover: covers[i] ?? null }));
  const perRow = frame.tall ? 2 : books.length;
  const width = Math.min(frame.tall ? (books.length > 2 ? 270 : 330) : 290, Math.floor((inner - gap * (perRow - 1)) / perRow));
  const rows = Array.from({ length: Math.ceil(books.length / perRow) }, (_, r) => books.slice(r * perRow, r * perRow + perRow));
  const title = clip(data.title, 64);
  const size = title.length > 40 ? 64 : title.length > 26 ? 76 : 88;
  const over = books.some((b) => b.votes != null);
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start", width: inner }}>
        <Eyebrow frame={frame}>{data.eyebrow}</Eyebrow>
        <div
          style={{
            ...gradientText(size, { marginTop: frame.tall ? 24 : 14 }),
            lineHeight: 1.06,
            letterSpacing: "-0.02em",
            textAlign: frame.tall ? "center" : "left",
          }}
        >
          {title}
        </div>
      </div>
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", width: inner }}>
        {rows.map((row, r) => (
          <div key={r} style={{ display: "flex", justifyContent: "center", marginTop: r ? gap : 0 }}>
            {row.map((book, i) => (
              <div key={i} style={{ display: "flex", flexDirection: "column", alignItems: "center", width, marginLeft: i ? gap : 0, opacity: over && !book.ahead ? 0.55 : 1 }}>
                <CoverTile look={frame.look} src={book.cover} title={book.title} width={width} />
                <div style={{ display: "flex", marginTop: 18, fontSize: books.length > 3 && !frame.tall ? 24 : 28, lineHeight: 1.2, fontWeight: 600, textAlign: "center", color: frame.look.ink }}>
                  {clip(book.title, books.length > 3 ? 32 : 40)}
                </div>
                {book.votes != null && <div style={{ display: "flex", marginTop: 6, fontSize: 28, color: book.ahead ? frame.look.mark : frame.look.soft }}>{votesLabel(book.votes)}</div>}
              </div>
            ))}
          </div>
        ))}
      </div>
    </Body>
  );
}

/** How a club's covers stand: up to four in a row (two on a tall picture), more in rows of the same length. */
export function showingRows(count: number, tall: boolean): number {
  if (tall) return count <= 1 ? 1 : count <= 4 ? 2 : 3;
  return count <= 4 ? Math.max(1, count) : Math.ceil(count / 2);
}

/**
 * The books a club is voting on, or has up next, for people who aren't in it: the club's emblem
 * and name, what it asks, and every book with its title. No votes and no names.
 */
function ClubShowingCard({ frame, data, covers }: { frame: Frame; data: ClubShowingCardData; covers: (string | null)[] }) {
  const inner = frame.width - 96 * 2;
  const books = data.books.map((book, i) => ({ ...book, cover: covers[i] ?? null }));
  const perRow = showingRows(books.length, frame.tall);
  const rows = Array.from({ length: Math.ceil(books.length / perRow) }, (_, r) => books.slice(r * perRow, r * perRow + perRow));
  const gap = rows.length > 1 ? 26 : 36;
  // As big as the row allows, and small enough that every row fits between the title and the foot.
  const most = frame.tall ? (rows.length > 2 ? 148 : rows.length > 1 ? (perRow > 2 ? 220 : 236) : 380) : rows.length > 1 ? 126 : 290;
  const width = Math.min(most, Math.floor((inner - gap * (perRow - 1)) / perRow));
  const crowded = width < 200;
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: "column", alignItems: frame.tall ? "center" : "flex-start", width: inner }}>
        <div style={{ display: "flex", alignItems: "center" }}>
          {data.look?.emblem ? (
            <div style={{ display: "flex", marginRight: 22 }}>
              <CardBookplate plate={data.look.emblem} size={frame.tall ? 104 : 84} />
            </div>
          ) : null}
          <div style={{ display: "flex", fontSize: frame.tall ? 44 : 38, fontWeight: 600, color: frame.look.mark }}>{clip(data.clubName.trim(), 34)}</div>
        </div>
        <div style={{ ...gradientText(frame.tall ? 92 : 66, { marginTop: frame.tall ? 32 : 20 }), lineHeight: 1.06, letterSpacing: "-0.02em", textAlign: frame.tall ? "center" : "left" }}>
          {data.title}
        </div>
      </div>
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", width: inner }}>
        {rows.map((row, r) => (
          <div key={r} style={{ display: "flex", justifyContent: "center", marginTop: r ? gap : 0 }}>
            {row.map((book, i) => (
              <div key={i} style={{ display: "flex", flexDirection: "column", alignItems: "center", width, marginLeft: i ? gap : 0 }}>
                <CoverTile look={frame.look} src={book.cover} title={book.title} width={width} />
                <div style={{ display: "flex", marginTop: crowded ? 10 : 18, fontSize: crowded ? 20 : 27, lineHeight: 1.2, fontWeight: 600, textAlign: "center", color: frame.look.ink }}>
                  {clip(book.title, crowded ? 22 : 32)}
                </div>
              </div>
            ))}
          </div>
        ))}
        {data.more ? <div style={{ display: "flex", marginTop: 20, fontSize: 28, color: frame.look.soft }}>{data.more}</div> : null}
      </div>
    </Body>
  );
}

/**
 * The club card: the club's emblem, name and motto, the books its members have in common standing
 * on a lit shelf, and what the club has read. In the club's own color. Names nobody.
 */
function ClubCard({ frame, theme, data, covers }: { frame: Frame; theme: QuoteCardTheme; data: ClubCardData; covers: (string | null)[] }) {
  const { look } = frame;
  // With no books in common yet, the emblem and the name have the picture to themselves.
  const tall = frame.tall || data.books.length === 0;
  const inner = frame.width - 96 * 2;
  const align = tall ? "center" : "flex-start";
  const name = clip(data.clubName.trim(), 44);
  const emblem = data.look.emblem ? <CardBookplate plate={data.look.emblem} size={tall ? 260 : 200} /> : null;
  const gap = tall ? 20 : 22;
  const count = Math.max(data.books.length, 1);
  const width = Math.min(tall ? 230 : 190, Math.floor((inner - gap * (count - 1)) / count));
  const glow = frame.tall ? 140 : 80;
  const [lamp, light] = theme === "paper" ? (["255,250,235", 0.95] as const) : (["255,232,190", 0.4] as const);
  const rgba = (rgb: string, alpha: number) => `rgba(${rgb},${alpha})`;
  return (
    <Body frame={frame}>
      <div style={{ display: "flex", flexDirection: tall ? "column" : "row", alignItems: "center", width: inner, ...(data.books.length === 0 ? { flex: 1, justifyContent: "center" } : {}) }}>
        {emblem && <div style={{ display: "flex", ...(tall ? { marginBottom: 40 } : { marginRight: 36 }) }}>{emblem}</div>}
        <div style={{ display: "flex", flexDirection: "column", alignItems: align, ...(tall ? { width: inner } : { flex: 1 }) }}>
          <div style={{ display: "flex", fontSize: name.length > 24 ? (tall ? 76 : 58) : tall ? 100 : 80, fontWeight: 600, lineHeight: 1.06, letterSpacing: "-0.02em", color: look.ink, textAlign: tall ? "center" : "left" }}>
            {name}
          </div>
          {data.look.motto && (
            <div style={{ display: "flex", marginTop: 20, padding: "8px 26px 10px", borderRadius: 999, fontSize: tall ? 38 : 32, backgroundColor: BOOKPLATE_PAPER, color: INK_COLORS[clubInk(data.look)] }}>{data.look.motto}</div>
          )}
        </div>
      </div>
      {data.books.length > 0 && (
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", width: inner, position: "relative" }}>
          <div
            style={{
              position: "absolute",
              display: "flex",
              left: -40,
              top: -glow,
              width: inner + 80,
              height: width * 1.5 + glow * 2,
              backgroundImage: `radial-gradient(ellipse 50% 50% at 50% 50%, ${rgba(lamp, light)} 0%, ${rgba(lamp, light * 0.36)} 55%, ${rgba(lamp, 0)} 100%)`,
            }}
          />
          <div style={{ display: "flex", alignItems: "flex-end" }}>
            {data.books.map((book, i) => (
              <CoverTile key={i} look={look} src={covers[i] ?? null} title={book.title} width={width} marginLeft={i ? gap : 0} shadow="0 10px 22px rgba(0,0,0,0.4)" />
            ))}
          </div>
          <div style={{ display: "flex", width: inner + 40, height: 16, borderRadius: 4, backgroundImage: "linear-gradient(rgba(255,255,255,0.55), rgba(255,255,255,0.16))", boxShadow: "0 12px 20px rgba(0,0,0,0.3)" }} />
        </div>
      )}
      <div style={{ display: "flex", justifyContent: tall ? "center" : "space-between", width: inner }}>
        {data.stats.map((stat, i) => (
          <div key={stat.label} style={{ display: "flex", flexDirection: "column", alignItems: align, marginLeft: i && tall ? 52 : 0 }}>
            <div style={{ display: "flex", fontSize: tall ? 76 : 62, fontWeight: 600, lineHeight: 1.1, letterSpacing: "-0.02em", color: look.ink }}>{stat.value}</div>
            <div style={{ display: "flex", fontSize: tall ? 31 : 27, color: look.soft }}>{stat.label}</div>
          </div>
        ))}
      </div>
    </Body>
  );
}

/** A cover as it goes on a card: the picture, or null when it wouldn't load. */
interface DrawnCover {
  title: string;
  src: string | null;
}

/**
 * Up to `count` covers in order. A few extra are tried to fill in for ones that won't load;
 * when there still aren't enough, those books keep their place with their title, so a slow
 * night at the cover service never makes a year look smaller. No covers at all: no row.
 */
async function loadCovers(books: BookCover[], count: number): Promise<DrawnCover[]> {
  const tried = await Promise.all(books.slice(0, count + 4).map(async (b) => ({ title: b.title, src: await loadCover(b.url) })));
  const loaded = tried.filter((c) => c.src).length;
  if (!loaded) return [];
  let missing = Math.max(0, Math.min(count, tried.length) - loaded);
  return tried.filter((c) => c.src || missing-- > 0).slice(0, count);
}

/** How far the card's edge is from the picture's, in a theme with a page behind it. */
const PANEL_INSET = 44;

/** Night or Paper in the reader's own colors. */
function themedLook(look: CardLook, theme: CardTheme): CardLook {
  return {
    ...look,
    ...(theme.page ? { base: theme.page[0], glow: `linear-gradient(140deg, ${theme.page.join(", ")})` } : {}),
    ink: theme.ink,
    soft: theme.soft,
    mark: theme.accent,
    accent: theme.accent,
  };
}

/** The picture as a PNG response. */
export async function renderShareCard(input: ShareCardInput, shape: QuoteCardShape, theme: QuoteCardTheme, plate: Bookplate | null = null): Promise<ImageResponse> {
  if (isReadingPicture(input)) return renderReadingPicture(input, shape, theme, plate);
  const size = QUOTE_CARD_SIZES[shape];
  const ownTheme = input.kind === "library_card" ? input.theme : input.kind === "club_card" ? clubTheme(input.data.look) : null;
  const own = ownTheme ? cardTheme(ownTheme, theme) : null;
  const frame: Frame = { look: own ? themedLook(CARD_LOOKS[theme], own) : CARD_LOOKS[theme], tall: shape === "tall", width: size.width };
  const art =
    input.kind === "year"
      ? loadCovers(input.data.covers, YEAR_COVERS[shape])
      : input.kind === "library_card"
        ? Promise.resolve(null)
      : input.kind === "month"
        ? input.covers
          ? loadCovers(input.data.covers, WRAP_COVERS[shape])
          : Promise.resolve([] as DrawnCover[])
        : input.kind === "finished" || input.kind === "club_pick" || input.kind === "club_finish"
        ? loadCover(input.data.coverUrl)
        : Promise.resolve(null);
  // A library card keeps every favorite in its place, so its covers are loaded one for one.
  // So does a vote: every book in it is one of the choices.
  const placed = input.kind === "library_card" ? input.data.favorites.slice(0, LIBRARY_CARD_COVERS) : input.kind === "pick_vote" || input.kind === "club_showing" || input.kind === "club_card" ? input.data.books : [];
  const shelfArt = Promise.all(placed.map((book) => loadCover(book.coverUrl)));
  const [fonts, loaded, shelf] = await Promise.all([cardFonts(), art, shelfArt]);
  const cover = typeof loaded === "string" ? loaded : null;

  const body =
    input.kind === "finished" ? (
      <Finished frame={frame} data={input.data} cover={cover} />
    ) : input.kind === "club_pick" ? (
      <ClubPick frame={frame} data={input.data} cover={cover} />
    ) : input.kind === "club_finish" ? (
      <ClubFinish frame={frame} data={input.data} cover={cover} />
    ) : input.kind === "streak" ? (
      <Streak frame={frame} data={input.data} />
    ) : input.kind === "portrait" ? (
      <Portrait frame={frame} data={input.data} />
    ) : input.kind === "library_card" ? (
      <LibraryCard frame={frame} data={input.data} named={input.named} covers={shelf} plate={plate} />
    ) : input.kind === "pick_vote" ? (
      <PickVoteCard frame={frame} data={input.data} covers={shelf} />
    ) : input.kind === "club_showing" ? (
      <ClubShowingCard frame={frame} data={input.data} covers={shelf} />
    ) : input.kind === "club_card" ? (
      <ClubCard frame={frame} theme={theme} data={input.data} covers={shelf} />
    ) : input.kind === "month" ? (
      <Month frame={frame} data={input.data} show={input.show} covers={Array.isArray(loaded) ? loaded : []} />
    ) : (
      <Year frame={frame} data={input.data} covers={Array.isArray(loaded) ? loaded : []} />
    );

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          position: "relative",
          flexDirection: "column",
          justifyContent: "space-between",
          alignItems: frame.tall ? "center" : "stretch",
          padding: size.padding,
          // Stories lay their own controls over the top and bottom of a tall picture.
          paddingTop: frame.tall ? size.padding + 180 : size.padding,
          paddingBottom: frame.tall ? size.padding + 130 : size.padding - 16,
          backgroundColor: frame.look.base,
          backgroundImage: frame.look.glow,
          color: frame.look.ink,
          fontFamily: "Fraunces",
        }}
      >
        {own?.panel && (
          <div
            style={{
              position: "absolute",
              left: PANEL_INSET,
              top: PANEL_INSET,
              width: size.width - PANEL_INSET * 2,
              height: size.height - PANEL_INSET * 2,
              borderRadius: 48,
              border: `2px solid ${frame.look.edge}`,
              backgroundColor: own.panel,
              boxShadow: "0 18px 44px rgba(0,0,0,0.22)",
            }}
          />
        )}
        {body}
        <div style={{ display: "flex", justifyContent: frame.tall ? "center" : input.kind === "club_showing" ? "flex-start" : "flex-end" }}>
          {input.kind === "library_card" ? (
            // The bookplate sits at the card's head, so the foot carries only the address: the reader's page, or the site.
            <CardBrand look={frame.look} size={frame.tall ? 34 : 28} address={libraryCardAddress(input.data, input.named)} />
          ) : input.kind === "pick_vote" ? (
            // Larger than on other pictures: this address is the point of it.
            <CardBrand look={{ ...frame.look, soft: frame.look.ink }} size={frame.tall ? 42 : 38} plate={plate} address={input.data.address} />
          ) : input.kind === "club_showing" ? (
            // The emblem is at the head, beside the club's name; the foot says what to do and where.
            <CardBrand look={{ ...frame.look, soft: frame.look.ink }} size={frame.tall ? 38 : 32} address={input.data.address} />
          ) : (
            <CardBrand look={frame.look} size={frame.tall ? 34 : 28} plate={plate} />
          )}
        </div>
      </div>
    ),
    { width: size.width, height: size.height, fonts, headers: { "Cache-Control": "private, no-store" } },
  );
}

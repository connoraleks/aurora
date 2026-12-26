import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import type { ReactNode } from "react";
import { ImageResponse } from "next/og";
import type { Bookplate } from "@/domain/bookplate";
import { checkoutTheme } from "@/domain/card-theme";
import { CHECKOUT_COLUMNS, CHECKOUT_HOLDER, CHECKOUT_LINES, checkoutCount, checkoutHolder, checkoutNumber, stampDate, type CheckoutCardData } from "@/domain/checkout-card";
import type { PageTheme } from "@/domain/profile-space";
import { QUOTE_CARD_SIZES, type QuoteCardShape, type QuoteCardTheme } from "@/domain/quote-card";
import {
  TOP_SHELF_PLACES,
  TOP_SHELF_TITLE,
  bookmarkOthers,
  bookmarkProgress,
  stackEyebrow,
  stackHeadline,
  stackLine,
  topShelfLine,
  topShelfRows,
  type BookmarkCardData,
  type StackBook,
  type StackCardData,
  type TopShelfCardData,
} from "@/domain/reading-pictures";
import { READING_MATCH, matchBooksLine, matchNames, type ReadingMatchData } from "@/domain/reading-match";
import { libraryCardAddress } from "@/domain/share-card";
import { SPINE_TYPE, textLength, titleHash, type SpineStyle } from "@/domain/spines";
import { toStars } from "@/domain/reviews";
import { addDays, daysBetween } from "@/domain/stats";
import { YEAR_COLOR_LINE, squareColor, yearColorBooks, yearColorDays, yearColorTitle, type YearColorData } from "@/domain/year-color";
import { CARD_LOOKS, CardBookplate, CardBrand, CoverTile, Star, cardFonts, clip, loadCover, toArrayBuffer, type CardLook } from "@/lib/card-art";

/**
 * Draws the bookmark, the stack and the top shelf (src/domain/reading-pictures.ts holds their
 * wording and arithmetic), the year in color (src/domain/year-color.ts), the back of the
 * library card (src/domain/checkout-card.ts) and a reading match (src/domain/reading-match.ts). Each is a thing with a wall behind it (or, for the
 * bookmark, with nothing behind it at all), so each lays itself out instead of using the panel
 * the other pictures share (src/lib/share-card.tsx). A picture, not a page: its colors are fixed here.
 */

export type ReadingPictureInput =
  | { kind: "bookmark"; data: BookmarkCardData }
  | { kind: "stack"; data: StackCardData }
  | { kind: "top_shelf"; data: TopShelfCardData }
  | { kind: "year_color"; data: YearColorData }
  /** `named`: the reader's name and page address are drawn. */
  /** `theme`: the reader's page theme, as on the card's front. */
  | { kind: "checkout_card"; data: CheckoutCardData; named: boolean; theme?: PageTheme | null }
  /** `named`: both readers' first names are drawn. */
  | { kind: "reading_match"; data: ReadingMatchData; named: boolean };

const KINDS: readonly string[] = ["bookmark", "stack", "top_shelf", "year_color", "checkout_card", "reading_match"] satisfies ReadingPictureInput["kind"][];
export const isReadingPicture = (input: { kind: string }): input is ReadingPictureInput => KINDS.includes(input.kind);

/** Stories lay their own controls over the top and bottom of a tall picture; nothing that matters goes there. */
const STORY_TOP = 250;
const STORY_BOTTOM = 220;

interface Drawing {
  body: ReactNode;
  width: number;
  height: number;
  /** The wall. None for a cut-out. */
  background?: string;
  spineFonts?: SpineStyle[];
  /** Whether anything on it is typed or stamped. */
  typed?: boolean;
}

/** A block placed on the picture. */
function At({ x, y, width, height, children, style }: { x: number; y: number; width: number; height?: number; children?: ReactNode; style?: React.CSSProperties }) {
  return <div style={{ display: "flex", position: "absolute", left: x, top: y, width, ...(height != null ? { height } : {}), ...style }}>{children}</div>;
}

/** The address, centered, with the reader's bookplate in front when they have one. */
function Address({ look, y, width, size, plate }: { look: CardLook; y: number; width: number; size: number; plate: Bookplate | null }) {
  return (
    <At x={0} y={y} width={width} style={{ justifyContent: "center" }}>
      <CardBrand look={look} size={size} plate={plate} />
    </At>
  );
}

// ---------------------------------------------------------------------------
// Bookmark
// ---------------------------------------------------------------------------

const BOOKMARK_LOOKS: Record<QuoteCardTheme, { strip: string; band: string; hole: string; track: string; before: string; look: CardLook }> = {
  paper: {
    strip: "#f6eee0",
    band: "#c65b45",
    hole: "#2a1d18",
    track: "#dccfba",
    before: "#b3a184",
    look: { ...CARD_LOOKS.paper, ink: "#2a1d18", soft: "#6a5a4c", mark: "#c65b45", edge: "rgba(42,29,24,0.16)", well: "#e9ddc8" },
  },
  night: {
    strip: "#211c1a",
    band: "#e8a44a",
    hole: "#f4efe4",
    track: "#40372f",
    before: "#85745c",
    look: { ...CARD_LOOKS.night, ink: "#f4efe4", soft: "#cbbfae", mark: "#f0b768", edge: "rgba(255,255,255,0.18)", well: "#332c28" },
  },
};

const RIBBON = { x: 50, y: 120, width: 560, notch: 110 } as const;

/** A ribbon with nothing behind it: every pixel outside it is see-through. */
function bookmark(data: BookmarkCardData, theme: QuoteCardTheme, cover: string | null, plate: Bookplate | null): Drawing {
  const { strip, band, hole, track, before, look } = BOOKMARK_LOOKS[theme];
  const { book } = data;
  const others = bookmarkOthers(data.others);
  const title = book ? clip(book.title.trim(), 48) : "";
  const amountSize = data.amount.length <= 3 ? 236 : data.amount.length <= 5 ? 170 : 132;
  const titleSize = title.length > 26 ? 38 : 46;
  // Worked out here, because the ribbon is as long as what's on it.
  const words = Math.round(amountSize * 1.02) + 76;
  const bookBlock = book ? 52 + 384 + 30 + Math.ceil((title.length * titleSize * 0.5) / 440) * Math.round(titleSize * 1.14) + 30 + 20 + 18 + 44 : 0;
  const foot = (others ? 46 : 0) + 52 + (plate ? 100 : 40);
  const top = 118;
  const length = top + words + bookBlock + foot + 44 + RIBBON.notch;
  const [w, r] = [RIBBON.width, 30];
  const bar = 410;
  const width = RIBBON.width + RIBBON.x * 2;
  const height = RIBBON.y + length + 40;
  const outline = `M${r} 0H${w - r}A${r} ${r} 0 0 1 ${w} ${r}V${length}L${w / 2} ${length - RIBBON.notch}L0 ${length}V${r}A${r} ${r} 0 0 1 ${r} 0Z`;
  return {
    width,
    height,
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} style={{ position: "absolute", left: 0, top: 0 }}>
          <g transform={`translate(${RIBBON.x} ${RIBBON.y})`}>
            <path d={outline} fill={strip} stroke={look.edge} strokeWidth={2} />
            <path d={`M${r} 0H${w - r}A${r} ${r} 0 0 1 ${w} ${r}V44H0V${r}A${r} ${r} 0 0 1 ${r} 0Z`} fill={band} />
            <circle cx={w / 2} cy={84} r={18} fill={hole} />
            <path d={`M${w / 2} 84C${w / 2 - 16} 20 ${w / 2 + 34} -40 ${w / 2 - 4} -108`} stroke={band} strokeWidth={11} strokeLinecap="round" fill="none" />
          </g>
        </svg>
        <div
          style={{
            display: "flex",
            position: "absolute",
            left: RIBBON.x,
            top: RIBBON.y + top,
            width: w,
            flexDirection: "column",
            alignItems: "center",
            color: look.ink,
          }}
        >
          <div style={{ display: "flex", fontSize: amountSize, fontWeight: 600, lineHeight: 1.02, letterSpacing: "-0.02em" }}>{data.amount}</div>
          <div style={{ display: "flex", height: 76, fontSize: 54, fontWeight: 600, lineHeight: 1.2 }}>{data.label}</div>
          {book && (
            <div style={{ display: "flex", flexDirection: "column", alignItems: "center", marginTop: 52 }}>
              <CoverTile look={look} src={cover} title={book.title} width={256} />
              <div style={{ display: "flex", width: 470, justifyContent: "center", marginTop: 30, fontSize: titleSize, fontWeight: 600, lineHeight: 1.14, textAlign: "center" }}>{title}</div>
              <div style={{ display: "flex", position: "relative", width: bar, height: 20, marginTop: 30, borderRadius: 10, overflow: "hidden", backgroundColor: track }}>
                <div style={{ position: "absolute", left: 0, top: 0, height: 20, width: Math.round((bar * book.from) / 100), backgroundColor: before }} />
                {/* Today's own part, never thinner than can be seen. */}
                <div
                  style={{
                    position: "absolute",
                    left: Math.min(bar - 8, Math.round((bar * book.from) / 100)),
                    top: 0,
                    height: 20,
                    width: Math.max(8, Math.round((bar * (book.to - book.from)) / 100)),
                    backgroundColor: band,
                  }}
                />
              </div>
              <div style={{ display: "flex", height: 44, marginTop: 18, fontSize: 34, fontWeight: 600 }}>{bookmarkProgress(book)}</div>
            </div>
          )}
          {others && <div style={{ display: "flex", height: 46, fontSize: 32, color: look.soft }}>{others}</div>}
          <div style={{ display: "flex", marginTop: 52 }}>
            <CardBrand look={look} size={32} plate={plate} />
          </div>
        </div>
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// The stack
// ---------------------------------------------------------------------------

const STACK_LOOKS: Record<QuoteCardTheme, { wall: string; rule: string; look: CardLook }> = {
  night: {
    wall: "linear-gradient(180deg, #1f4a3d, #193b31)",
    rule: "#e9dcbc",
    look: { ...CARD_LOOKS.night, ink: "#f6eedb", soft: "#cfe0cf", mark: "#b9d3bd" },
  },
  paper: {
    wall: "linear-gradient(180deg, #dfe8da, #cfdccb)",
    rule: "#4b5f50",
    look: { ...CARD_LOOKS.paper, ink: "#1f3329", soft: "#43574a", mark: "#3f6b55" },
  },
};

/** A wooden top seen from the front: a lit edge, then its face. */
const TABLE = "linear-gradient(180deg, #a8733f, #a8733f 22px, #7c5029 22px, #6d4522)";
/** What sits on the wood is always read off dark brown. */
const ON_WOOD: CardLook = { ...CARD_LOOKS.night, soft: "#f6eedb" };

const SPINE_FAMILY: Record<SpineStyle, string> = {
  engraved: "Cinzel",
  tech: "Exo 2",
  condensed: "Oswald",
  poster: "Bebas Neue",
  heavy: "Anton",
  bookish: "Libre Baskerville",
  rounded: "Fredoka",
  plain: "Fraunces",
};

/** One book lying down: its bands at the left, its title along it, its author's name at the end. */
function LyingSpine({ book, x, y, longest, thickness }: { book: StackBook; x: number; y: number; longest: number; thickness: number }) {
  const { base, accent, ink } = book.palette;
  const type = SPINE_TYPE[book.style];
  const length = Math.round(longest * book.length);
  const authorSize = Math.min(26, Math.round(thickness * 0.34));
  const author = book.author && thickness >= 44 ? clip(book.author, 14) : null;
  const room = length - 84 - 36 - (author ? author.length * authorSize * 0.56 + 28 : 0);
  // As large as the spine's thickness and the title's length allow; past the smallest, it's cut.
  const biggest = Math.min(thickness * 0.56, 62) * type.scale;
  const smallest = Math.min(biggest, 24);
  const long = textLength(book.title, book.style);
  const size = Math.max(smallest, Math.min(biggest, room / long));
  const title = clip(book.title, Math.max(6, Math.floor((book.title.length * room) / (size * long) + 0.01)));
  return (
    <div
      style={{
        display: "flex",
        position: "absolute",
        left: x,
        top: y,
        width: length,
        height: thickness,
        alignItems: "center",
        justifyContent: "space-between",
        paddingLeft: 84,
        paddingRight: 36,
        borderRadius: Math.min(7, Math.round(thickness / 6)),
        backgroundColor: base,
        // Round along its length: light from above, shade underneath. The line keeps two dark books apart.
        backgroundImage: "linear-gradient(180deg, rgba(255,255,255,0.24), rgba(255,255,255,0.03) 26%, rgba(0,0,0,0.06) 62%, rgba(0,0,0,0.36))",
        borderTop: "1px solid rgba(255,255,255,0.22)",
        color: ink,
      }}
    >
      <div style={{ position: "absolute", left: 32, top: 0, width: 9, height: thickness, backgroundColor: accent, opacity: 0.9 }} />
      <div style={{ position: "absolute", left: 48, top: 0, width: 4, height: thickness, backgroundColor: accent, opacity: 0.6 }} />
      <div style={{ display: "flex", fontFamily: SPINE_FAMILY[book.style], fontSize: size, fontWeight: 600, lineHeight: 1, letterSpacing: type.upper ? "0.03em" : "0", whiteSpace: "nowrap" }}>
        {type.upper ? title.toUpperCase() : title}
      </div>
      {author && <div style={{ display: "flex", fontSize: authorSize, fontWeight: 600, lineHeight: 1, whiteSpace: "nowrap" }}>{author}</div>}
    </div>
  );
}

function stack(data: StackCardData, shape: QuoteCardShape, theme: QuoteCardTheme, plate: Bookplate | null): Drawing {
  const { width, height } = QUOTE_CARD_SIZES[shape];
  const tall = shape === "tall";
  const { wall, rule, look } = STACK_LOOKS[theme];
  const table = tall ? height - STORY_BOTTOM - 180 : 914;
  const words = tall ? STORY_TOP : 64;
  // Under the words, down to the table. A short stack isn't blown up past what a book looks like.
  const wordsHeight = tall ? 490 : 244;
  const perInch = Math.min(tall ? 150 : 130, (table - words - wordsHeight) / data.inches);
  const left = tall ? 190 : 180;
  const longest = width - left - 60;
  const [big, small] = stackHeadline(data.inches);

  // Built up from the table, so rounding never leaves a gap between two books.
  const tops: { book: StackBook; y: number; thickness: number }[] = [];
  let measured = 0;
  for (const book of [...data.books].reverse()) {
    const bottom = Math.round(table - measured * perInch);
    measured += book.inches;
    const y = Math.round(table - measured * perInch);
    tops.push({ book, y, thickness: bottom - y });
  }
  const stackTop = Math.round(table - measured * perInch);
  const everyLabel = perInch >= 44 ? 1 : 2;
  const marks = Array.from({ length: Math.floor(data.inches * 2) }, (_, i) => (i + 1) / 2);

  return {
    width,
    height,
    background: wall,
    spineFonts: data.books.map((b) => b.style),
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        <At x={tall ? 84 : 72} y={words} width={width - 150} style={{ flexDirection: "column" }}>
          <div style={{ display: "flex", fontSize: tall ? 48 : 36, color: look.mark }}>{stackEyebrow(data.books.length)}</div>
          <div style={{ display: "flex", flexDirection: tall ? "column" : "row", marginTop: tall ? 10 : 4, fontSize: tall ? 128 : 84, fontWeight: 600, lineHeight: 1.04, letterSpacing: "-0.02em", color: look.ink }}>
            <div style={{ display: "flex", marginRight: 22 }}>{big}</div>
            <div style={{ display: "flex" }}>{small}</div>
          </div>
          <div style={{ display: "flex", marginTop: tall ? 26 : 12, fontSize: tall ? 38 : 30, color: look.soft }}>{stackLine(data)}</div>
        </At>

        {/* The ruler stands on the table beside the stack and is as tall as it. */}
        <At x={left - 50} y={stackTop} width={4} height={table - stackTop} style={{ backgroundColor: rule }} />
        {marks.map((inch) => {
          const whole = Number.isInteger(inch);
          const y = Math.round(table - inch * perInch);
          return (
            <At key={inch} x={left - 50 - (whole ? 34 : 18)} y={y} width={whole ? 34 : 18} height={3} style={{ backgroundColor: rule }}>
              {whole && inch % everyLabel === 0 && (
                <div style={{ display: "flex", position: "absolute", left: -54, top: -20, width: 44, height: 40, justifyContent: "flex-end", alignItems: "center", fontSize: 30, fontWeight: 600, color: rule }}>{inch}</div>
              )}
            </At>
          );
        })}

        {tops.map(({ book, y, thickness }, i) => (
          <LyingSpine key={i} book={book} x={left + Math.round(titleHash(`${book.title}.`) * longest * (1 - book.length))} y={y} longest={longest} thickness={thickness} />
        ))}

        <At x={0} y={table} width={width} height={height - table} style={{ backgroundImage: TABLE }} />
        <Address look={ON_WOOD} y={table + (tall ? 90 : 62) - (plate ? 30 : 0)} width={width} size={tall ? 36 : 30} plate={plate} />
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// Top shelf
// ---------------------------------------------------------------------------

const SHELF_LOOKS: Record<QuoteCardTheme, { wall: string; look: CardLook }> = {
  night: {
    wall: "radial-gradient(circle at 50% 30%, #a84c2a, #6e2b1c 72%)",
    look: { ...CARD_LOOKS.night, ink: "#fff3dc", soft: "#f6d9b8", well: "#7d3a26" },
  },
  paper: {
    wall: "radial-gradient(circle at 50% 30%, #fbf5ea, #ecdfc9 78%)",
    look: { ...CARD_LOOKS.paper, ink: "#33230f", soft: "#6b553a", well: "#e2d2b6" },
  },
};
const BOARD = "linear-gradient(180deg, #d9a066, #d9a066 26%, #a86c39 26%, #a86c39 80%, #6f4320 80%)";
const BRASS = "linear-gradient(180deg, #f0d48b, #c99b42)";
const ON_BRASS = "#33230a";

/** A cover standing on a board, with its brass plate when it placed. */
interface Standing {
  /** Which book, best first. */
  at: number;
  /** The middle of the cover. */
  x: number;
  width: number;
}

function topShelf(data: TopShelfCardData, shape: QuoteCardShape, theme: QuoteCardTheme, covers: (string | null)[], plate: Bookplate | null): Drawing {
  const { width, height } = QUOTE_CARD_SIZES[shape];
  const tall = shape === "tall";
  const { wall, look } = SHELF_LOOKS[theme];
  const boardHeight = 40;
  const inset = 60;
  const middle = width / 2;

  // Tall: first place alone, then two, then four. Square has no room for that, so its top
  // shelf is a podium of three with first place in the middle, and the rest stand below.
  const shelves: Standing[][] = tall
    ? topShelfRows(data.books).map((row, r) => {
        const w = [252, 188, 154][r];
        const gap = [0, 320, 222][r];
        const first = [0, 1, 3][r];
        return row.map((_, i) => ({ at: first + i, x: middle + (i - (row.length - 1) / 2) * gap, width: w }));
      })
    : [
        [
          { at: 0, x: middle, width: 250 },
          { at: 1, x: middle - 290, width: 196 },
          { at: 2, x: middle + 290, width: 196 },
        ],
        data.books.slice(3).map((_, i, rest) => ({ at: 3 + i, x: middle + (i - (rest.length - 1) / 2) * 214, width: 146 })),
      ].filter((row) => row.length > 0);

  const words = tall ? STORY_TOP : 58;
  const foot = height - (tall ? STORY_BOTTOM : 40) - (plate ? 100 : 48);
  const rowHeight = (row: Standing[]) => Math.round(Math.max(...row.map((s) => s.width)) * 1.5);
  const from = words + (tall ? 210 : 158);
  const needed = shelves.reduce((sum, row) => sum + rowHeight(row) + boardHeight, 0);
  // What's left over goes between the shelves, evenly.
  const gap = Math.max(10, Math.min(tall ? 150 : 110, (foot - from - needed) / (shelves.length + 0.6)));
  const boards = shelves.reduce<number[]>((done, row, r) => [...done, Math.round((r ? done[r - 1] + boardHeight : from) + gap + rowHeight(row))], []);

  return {
    width,
    height,
    background: wall,
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        <At x={0} y={words} width={width} style={{ flexDirection: "column", alignItems: "center" }}>
          <div style={{ display: "flex", fontSize: tall ? 108 : 80, fontWeight: 600, lineHeight: 1.1, letterSpacing: "-0.015em", color: look.ink }}>{TOP_SHELF_TITLE}</div>
          <div style={{ display: "flex", marginTop: tall ? 10 : 4, fontSize: tall ? 40 : 32, color: look.soft }}>{topShelfLine(data.outOf)}</div>
        </At>
        {shelves.map((row, r) => {
          const board = boards[r];
          return (
            <div key={r} style={{ display: "flex", position: "absolute", left: 0, top: 0, width, height }}>
              {row.map((s) => (
                <At key={s.at} x={Math.round(s.x - s.width / 2)} y={board - Math.round(s.width * 1.5)} width={s.width}>
                  <CoverTile look={look} src={covers[s.at] ?? null} title={data.books[s.at].title} width={s.width} shadow="0 16px 30px rgba(0,0,0,0.4)" />
                </At>
              ))}
              <At x={inset} y={board} width={width - inset * 2} height={boardHeight} style={{ backgroundImage: BOARD, borderRadius: 4 }} />
              <At x={inset} y={board + boardHeight} width={width - inset * 2} height={44} style={{ backgroundImage: "linear-gradient(180deg, rgba(0,0,0,0.34), rgba(0,0,0,0))" }} />
              {row
                .filter((s) => s.at < TOP_SHELF_PLACES.length)
                .map((s) => (
                  <At key={s.at} x={Math.round(s.x - 48)} y={board - 1} width={96} height={42} style={{ alignItems: "center", justifyContent: "center", borderRadius: 6, backgroundImage: BRASS, fontSize: 30, fontWeight: 600, color: ON_BRASS }}>
                    {TOP_SHELF_PLACES[s.at]}
                  </At>
                ))}
            </div>
          );
        })}
        <Address look={look} y={foot} width={width} size={tall ? 36 : 30} plate={plate} />
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// Year in color
// ---------------------------------------------------------------------------

const YEAR_LOOKS: Record<QuoteCardTheme, { ground: string; blank: string; ahead: string; plain: string; look: CardLook }> = {
  paper: { ground: "#f5f0e8", blank: "#e6dfd2", ahead: "#cfc5b3", plain: "#a99d88", look: { ...CARD_LOOKS.paper, soft: "#5d5548" } },
  night: { ground: "#14110f", blank: "#2a2522", ahead: "#4a423c", plain: "#7d746a", look: { ...CARD_LOOKS.night, soft: "#cbbfae" } },
};
const MONTH_LETTERS = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"];

/** Tall: a column for each month. Square: a row for each month. */
function yearColor(data: YearColorData, shape: QuoteCardShape, theme: QuoteCardTheme, plate: Bookplate | null): Drawing {
  const { width, height } = QUOTE_CARD_SIZES[shape];
  const tall = shape === "tall";
  const { ground, blank, ahead, plain, look } = YEAR_LOOKS[theme];
  const side = tall ? 84 : 64;
  const words = tall ? STORY_TOP : 50;
  const end = height - (tall ? STORY_BOTTOM : 44);
  // On the square the numbers need the foot's whole width, so the bookplate goes beside the title.
  const brand = tall && plate ? 102 : 48;
  const { most } = data;
  const facts = [yearColorDays(data), yearColorBooks(data)].filter((f) => f != null);

  const factsTop = tall ? end - brand - 30 - (most ? 62 : 0) - 78 : end - Math.max(brand, 78 + (most ? 56 : 0));
  const grid = {
    x: tall ? side : side + 52,
    y: words + (tall ? 236 : 156),
    right: width - side,
    bottom: factsTop - (tall ? 34 : 30),
  };
  const [columns, rows] = tall ? [12, 31] : [31, 12];
  const stepX = (grid.right - grid.x) / columns;
  const stepY = (grid.bottom - grid.y) / rows;
  const [gapX, gapY] = tall ? [9, 6] : [5, 9];
  const square = { width: stepX - gapX, height: stepY - gapY };

  const first = `${data.year}-01-01`;
  const squares = Array.from({ length: daysBetween(first, `${data.year}-12-31`) + 1 }, (_, i) => {
    const day = addDays(first, i);
    const [month, date] = [Number(day.slice(5, 7)) - 1, Number(day.slice(8, 10)) - 1];
    const [column, row] = tall ? [month, date] : [date, month];
    const palette = data.days.get(day);
    return { day, x: grid.x + column * stepX, y: grid.y + row * stepY, fill: palette ? squareColor(palette, ground) : palette === null ? plain : day > data.until ? null : blank };
  });

  return {
    width,
    height,
    background: `linear-gradient(${ground}, ${ground})`,
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        <At x={side} y={words} width={width - side * 2} style={{ flexDirection: "column" }}>
          <div style={{ display: "flex", fontSize: tall ? 104 : 76, fontWeight: 600, lineHeight: 1.08, letterSpacing: "-0.02em", color: look.ink }}>{yearColorTitle(data.year)}</div>
          <div style={{ display: "flex", marginTop: tall ? 12 : 2, fontSize: tall ? 31 : 29, lineHeight: 1.35, color: look.soft }}>{YEAR_COLOR_LINE}</div>
        </At>
        {plate && !tall && (
          <At x={width - side - 100} y={words - 2} width={100}>
            <CardBookplate plate={plate} size={100} />
          </At>
        )}
        {MONTH_LETTERS.map((letter, m) => (
          <At
            key={m}
            x={tall ? grid.x + m * stepX : side}
            y={tall ? grid.y - 46 : grid.y + m * stepY}
            width={tall ? square.width : 34}
            height={tall ? 40 : square.height}
            style={{ alignItems: "center", justifyContent: "center", fontSize: tall ? 30 : 26, fontWeight: 600, color: look.soft }}
          >
            {letter}
          </At>
        ))}
        <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} style={{ position: "absolute", left: 0, top: 0 }}>
          {squares.map(({ day, x, y, fill }) =>
            fill ? (
              <rect key={day} x={x} y={y} width={square.width} height={square.height} rx={5} fill={fill} />
            ) : (
              <rect key={day} x={x + 1} y={y + 1} width={square.width - 2} height={square.height - 2} rx={4} fill="none" stroke={ahead} strokeWidth={2} />
            ),
          )}
        </svg>
        <At x={side} y={factsTop} width={width - side * 2} style={{ flexDirection: "column" }}>
          <div style={{ display: "flex", height: 78, alignItems: "baseline" }}>
            {facts.map((fact) => (
              <div key={fact.label} style={{ display: "flex", alignItems: "baseline", marginRight: tall ? 52 : 32 }}>
                <div style={{ display: "flex", fontSize: tall ? 66 : 56, fontWeight: 600, color: look.ink }}>{fact.amount}</div>
                <div style={{ display: "flex", marginLeft: 14, fontSize: tall ? 34 : 29, color: look.soft }}>{fact.label}</div>
              </div>
            ))}
          </div>
          {most && (
            <div style={{ display: "flex", height: tall ? 62 : 56, alignItems: "center", fontSize: tall ? 34 : 29, color: look.soft }}>
              <div style={{ width: 30, height: 30, borderRadius: 6, marginRight: 16, backgroundColor: squareColor(most.palette, ground) }} />
              {`${most.days} ${most.days === 1 ? "day" : "days"} with ${clip(most.title.trim(), tall ? 32 : 28)}`}
            </div>
          )}
        </At>
        <At x={side} y={end - brand} width={width - side * 2} height={brand} style={{ alignItems: "flex-end", justifyContent: tall ? "flex-start" : "flex-end" }}>
          <CardBrand look={look} size={tall ? 34 : 28} plate={tall ? plate : null} />
        </At>
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// Checkout card
// ---------------------------------------------------------------------------

const CHECKOUT_LOOKS: Record<QuoteCardTheme, { wall: string; card: string; ink: string; faded: string; red: string; rule: string; pocket: string; lip: string; onPocket: string; stamps: string[] }> = {
  night: { wall: "radial-gradient(circle at 50% 25%, #6d2631, #3f141b 80%)", card: "#efe0bd", ink: "#2b2620", faded: "#5b4c37", red: "#8d2f3b", rule: "#9fb3b4", pocket: "#c9a469", lip: "#e2c28b", onPocket: "#3a2814", stamps: ["#8d2f3b", "#4b3a86", "#4b3a86"] },
  paper: { wall: "radial-gradient(circle at 50% 25%, #dfe8e2, #b9cbc1 85%)", card: "#fdf6e6", ink: "#2b2620", faded: "#6a5a44", red: "#9c3440", rule: "#b3c4c4", pocket: "#d9b87f", lip: "#f0d7a6", onPocket: "#3a2814", stamps: ["#9c3440", "#4b3a86", "#33556e"] },
};
const STAMPED = "Special Elite";
const TYPED = "Courier Prime, Courier Prime Ext, Fraunces";

type CheckoutLook = (typeof CHECKOUT_LOOKS)[QuoteCardTheme] & { accent?: string };

/** The card, a little crooked, standing in its pocket. In a theme of the reader's own, the wall and pocket are its page and cards. */
function checkoutCard(data: CheckoutCardData, named: boolean, shape: QuoteCardShape, theme: QuoteCardTheme, plate: Bookplate | null, own: PageTheme | null): Drawing {
  const { width, height } = QUOTE_CARD_SIZES[shape];
  const tall = shape === "tall";
  const themed = own && checkoutTheme(own, theme, CHECKOUT_LOOKS[theme].card);
  const c: CheckoutLook = themed
    ? { ...CHECKOUT_LOOKS[theme], ...themed, wall: `linear-gradient(140deg, ${themed.wall.join(", ")})`, stamps: [themed.red, themed.stamp, themed.stamp] }
    : CHECKOUT_LOOKS[theme];
  const look: CardLook = { ...CARD_LOOKS.paper, ink: c.onPocket, soft: c.onPocket, mark: c.red, well: "rgba(43,38,32,0.1)", edge: "rgba(43,38,32,0.12)", accent: c.accent };
  const lines = CHECKOUT_LINES[shape];
  const row = tall ? 86 : 72;
  const card = { x: tall ? 84 : 92, y: tall ? 214 : 44, width: width - (tall ? 168 : 184), pad: 46 };
  const pocket = { x: tall ? 44 : 52, y: tall ? 1366 : 760, width: width - (tall ? 88 : 104), height: tall ? 400 : 380 };
  const stamp = 226;
  const star = 26;
  const holder = clip(checkoutHolder(data, named).trim(), 30);
  const newest = data.entries[0].finishedOn;
  const unit = pocket.width / 492;

  return {
    width,
    height,
    background: c.wall,
    typed: true,
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        <At
          x={card.x}
          y={card.y}
          width={card.width}
          height={pocket.y - card.y + 120}
          style={{ flexDirection: "column", padding: `${tall ? 44 : 32}px ${card.pad}px 0`, backgroundColor: c.card, borderRadius: 14, transform: "rotate(-1.2deg)", boxShadow: "0 24px 60px rgba(0,0,0,0.35)" }}
        >
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start" }}>
            <div style={{ display: "flex", flexDirection: "column" }}>
              <div style={{ display: "flex", fontSize: tall ? 38 : 30, lineHeight: 1.1, color: c.faded }}>{CHECKOUT_HOLDER}</div>
              <div style={{ display: "flex", marginTop: 4, fontSize: holder.length > 20 ? (tall ? 50 : 42) : tall ? 68 : 54, fontWeight: 600, lineHeight: 1.1, letterSpacing: "-0.01em", color: c.ink }}>{holder}</div>
            </div>
            <div style={{ display: "flex", paddingTop: 6, fontFamily: TYPED, fontSize: tall ? 34 : 30, fontWeight: 600, color: c.red }}>{checkoutNumber(data.books)}</div>
          </div>
          <div style={{ display: "flex", marginTop: tall ? 36 : 18, paddingBottom: 10, borderBottom: `5px solid ${c.red}`, fontFamily: TYPED, fontSize: 26, fontWeight: 600, color: c.faded }}>
            <div style={{ display: "flex", width: stamp + 22 }}>{CHECKOUT_COLUMNS[0]}</div>
            <div style={{ display: "flex", flex: 1 }}>{CHECKOUT_COLUMNS[1]}</div>
            <div style={{ display: "flex" }}>{CHECKOUT_COLUMNS[2]}</div>
          </div>
          {Array.from({ length: lines }, (_, i) => {
            const entry = data.entries[i];
            // Every stamp lands its own way, and the same way each time the card is drawn.
            const chance = entry ? titleHash(entry.title) : 0;
            const stars = entry?.rating ? toStars(entry.rating) : null;
            return (
              <div key={i} style={{ display: "flex", height: row, alignItems: "center", borderBottom: `2px solid ${c.rule}` }}>
                <div style={{ display: "flex", width: stamp, height: row, alignItems: "center", borderRight: `2px solid ${c.red}66` }}>
                  {entry && (
                    <div style={{ display: "flex", marginLeft: 6 + Math.round(chance * 12), fontFamily: STAMPED, fontSize: 38, lineHeight: 1, opacity: 0.88, color: c.stamps[Math.floor(chance * 997) % c.stamps.length], transform: `rotate(${(chance * 9 - 5).toFixed(1)}deg)` }}>
                      {stampDate(entry.finishedOn, newest)}
                    </div>
                  )}
                </div>
                <div style={{ display: "flex", flex: 1, paddingLeft: 20, paddingRight: 14, fontFamily: TYPED, fontSize: entry && entry.title.length > 22 ? 25 : 31, fontWeight: 600, lineHeight: 1.12, color: c.ink }}>{entry ? clip(entry.title.trim(), 46) : ""}</div>
                {stars != null && (
                  <div style={{ display: "flex" }}>
                    {[0, 1, 2, 3, 4].map((n) => (
                      <Star key={n} size={star} fill={Math.max(0, Math.min(1, stars - n))} look={look} />
                    ))}
                  </div>
                )}
              </div>
            );
          })}
        </At>
        <svg width={pocket.width} height={pocket.height} viewBox={`0 0 492 ${pocket.height / unit}`} style={{ position: "absolute", left: pocket.x, top: pocket.y }}>
          <path d={`M0 0L176 28C200 62 292 62 316 28L492 0V${pocket.height / unit}H0Z`} fill={c.pocket} />
          <path d="M0 0L176 28C200 62 292 62 316 28L492 0V9L316 37C292 72 200 72 176 37L0 9Z" fill={c.lip} />
        </svg>
        <At x={0} y={pocket.y + (tall ? 166 : 144)} width={width} style={{ justifyContent: "center", fontSize: tall ? 48 : 38, fontWeight: 600, color: c.onPocket }}>
          {checkoutCount(data.books)}
        </At>
        <At x={0} y={pocket.y + (tall ? 232 : 200)} width={width} height={plate ? 102 : 60} style={{ justifyContent: "center", alignItems: "center" }}>
          <CardBrand look={look} size={tall ? 32 : 28} plate={plate} address={libraryCardAddress(data, named)} />
        </At>
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// Reading match
// ---------------------------------------------------------------------------

const MATCH_LOOKS: Record<QuoteCardTheme, { mine: string; onMine: string; theirs: string; onTheirs: string; card: string; look: CardLook; myStars: string; theirStars: string }> = {
  paper: { mine: "#f2b84b", onMine: "#33230a", theirs: "#2c6e8f", onTheirs: "#ffffff", card: "#fffaf0", look: { ...CARD_LOOKS.paper, ink: "#1d2a33", soft: "#53606a", well: "#ded5c4", edge: "rgba(29,42,51,0.12)" }, myStars: "#c98516", theirStars: "#2c6e8f" },
  night: { mine: "#a86a1b", onMine: "#fff3dc", theirs: "#1d4a63", onTheirs: "#eaf4fa", card: "#16130f", look: { ...CARD_LOOKS.night, soft: "#cbbfae", well: "#3a332c" }, myStars: "#f0b768", theirStars: "#7cc0e0" },
};

/** One reader on each half, their match over the line between them, and what it rests on below. */
function readingMatch(data: ReadingMatchData, named: boolean, shape: QuoteCardShape, theme: QuoteCardTheme, covers: (string | null)[], disputed: string | null): Drawing {
  const { width, height } = QUOTE_CARD_SIZES[shape];
  const tall = shape === "tall";
  const c = MATCH_LOOKS[theme];
  const names = matchNames(data, named);
  const { loved, argument } = data;
  const circle = tall ? { y: 356, size: 440 } : { y: 48, size: 432 };
  // Beside the circle on a square, over it on a tall one.
  const nameWidth = tall ? width / 2 - 40 : (width - circle.size) / 2 - 24;
  // Both the size the longer one needs.
  const nameSize = Math.min(tall ? 92 : 76, Math.floor((nameWidth - 24) / (Math.max(names.me.length, names.friend.length) * 0.56)));
  const side = tall ? 72 : 48;
  const panels = { y: tall ? 830 : 520, height: tall ? 766 : 440 };
  const pad = tall ? 40 : 30;
  // Side by side on a square, unless there is only one of them.
  const wide = tall || !loved;
  const lovedWidth = tall || !argument ? width - side * 2 : 500;
  const shown = loved?.books ?? [];
  // On a square beside an argument there is room for two and two, or up to three bigger ones.
  const narrow = !tall && argument != null;
  const perRow = narrow && shown.length === 4 ? 2 : 4;
  const cover = tall ? 160 : !narrow ? 190 : [200, 184, 130, 100][shown.length - 1];
  const rows = [shown.slice(0, perRow), shown.slice(perRow)].filter((row) => row.length);
  const panel = { display: "flex", flexDirection: "column", backgroundColor: c.card, borderRadius: 34, padding: pad } as const;
  const heading = { display: "flex", fontSize: tall ? 42 : 33, fontWeight: 600, lineHeight: 1.15, color: c.look.ink } as const;

  const stars = (name: string, rating: number, mark: string) => (
    <div style={{ display: "flex", flexDirection: wide ? "row" : "column", alignItems: wide ? "center" : "flex-start", marginTop: tall ? 18 : 14 }}>
      <div style={{ display: "flex", ...(wide ? { width: 240 } : {}), fontSize: tall ? 36 : 28, fontWeight: 600, color: c.look.soft }}>{clip(name, 12)}</div>
      <div style={{ display: "flex", marginTop: wide ? 0 : 4 }}>
        {[0, 1, 2, 3, 4].map((n) => (
          <Star key={n} size={tall ? 46 : 34} fill={Math.max(0, Math.min(1, toStars(rating) - n))} look={{ ...c.look, mark }} />
        ))}
      </div>
    </div>
  );

  return {
    width,
    height,
    background: `linear-gradient(90deg, ${c.mine} 50%, ${c.theirs} 50%)`,
    body: (
      <div style={{ display: "flex", width, height, position: "relative" }}>
        {(["me", "friend"] as const).map((who) => (
          <At
            key={who}
            x={who === "me" ? (tall ? 20 : 12) : width - nameWidth - (tall ? 20 : 12)}
            y={tall ? STORY_TOP : circle.y}
            width={nameWidth}
            height={tall ? 100 : circle.size}
            style={{ alignItems: "center", justifyContent: "center", fontSize: nameSize, fontWeight: 600, letterSpacing: "-0.01em", color: who === "me" ? c.onMine : c.onTheirs }}
          >
            {names[who]}
          </At>
        ))}
        <At
          x={(width - circle.size) / 2}
          y={circle.y}
          width={circle.size}
          height={circle.size}
          style={{ flexDirection: "column", alignItems: "center", justifyContent: "center", borderRadius: circle.size / 2, backgroundColor: c.card, boxShadow: "0 18px 50px rgba(0,0,0,0.28)" }}
        >
          <div style={{ display: "flex", fontSize: Math.round(circle.size * (data.percent === 100 ? 0.31 : 0.36)), fontWeight: 600, lineHeight: 1, letterSpacing: "-0.03em", color: c.look.ink }}>{`${data.percent}%`}</div>
          <div style={{ display: "flex", marginTop: 10, fontSize: tall ? 44 : 40, fontWeight: 600, color: c.look.ink }}>{READING_MATCH.match}</div>
          <div style={{ display: "flex", marginTop: 4, fontSize: tall ? 32 : 29, color: c.look.soft }}>{matchBooksLine(data.books)}</div>
        </At>
        <At x={side} y={panels.y} width={width - side * 2} height={panels.height} style={{ flexDirection: tall ? "column" : "row", justifyContent: "center", alignItems: "stretch" }}>
          {loved && (
            <div style={{ ...panel, width: lovedWidth, ...(tall ? { height: 392 } : {}), ...(tall && argument ? { marginBottom: 30 } : {}), ...(!tall && argument ? { marginRight: 24 } : {}) }}>
              <div style={heading}>{loved.title}</div>
              <div style={{ display: "flex", flexDirection: "column", flex: 1, justifyContent: "center" }}>
                {rows.map((row, r) => (
                  <div key={r} style={{ display: "flex", justifyContent: "center", marginTop: r ? 16 : 20 }}>
                    {row.map((book, i) => (
                      <CoverTile key={i} look={c.look} src={covers[r * perRow + i] ?? null} title={book.title} width={cover} marginLeft={i ? (tall ? 44 : 22) : 0} shadow="0 10px 22px rgba(0,0,0,0.28)" />
                    ))}
                  </div>
                ))}
              </div>
            </div>
          )}
          {argument ? (
            <div style={{ ...panel, ...(tall ? { height: 344 } : { flex: 1 }) }}>
              <div style={heading}>{READING_MATCH.argument}</div>
              <div style={{ display: "flex", flex: 1, marginTop: 20, alignItems: "center" }}>
                <CoverTile look={c.look} src={disputed} title={argument.title} width={tall ? 130 : wide ? 170 : 150} />
                <div style={{ display: "flex", flexDirection: "column", flex: 1, marginLeft: tall ? 36 : 26 }}>
                  {wide && <div style={{ display: "flex", fontSize: 36, fontWeight: 600, lineHeight: 1.15, color: c.look.ink }}>{clip(argument.title, 44)}</div>}
                  {stars(names.me, argument.mine, c.myStars)}
                  {stars(names.friend, argument.theirs, c.theirStars)}
                </div>
              </div>
            </div>
          ) : (
            !loved && (
              <div style={{ ...panel, ...(tall ? { height: 260 } : { flex: 1 }), justifyContent: "center" }}>
                <div style={heading}>{READING_MATCH.peace}</div>
                <div style={{ display: "flex", marginTop: 14, fontSize: tall ? 36 : 32, color: c.look.soft }}>{READING_MATCH.peaceLine}</div>
              </div>
            )
          )}
        </At>
        <At x={0} y={tall ? height - STORY_BOTTOM - 72 : height - 84} width={width} style={{ justifyContent: "center" }}>
          <div style={{ display: "flex", borderRadius: 40, padding: "12px 30px", backgroundColor: c.card }}>
            <CardBrand look={c.look} size={tall ? 34 : 28} />
          </div>
        </At>
      </div>
    ),
  };
}

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

// The spines' faces (SIL Open Font License, src/assets/fonts), the same files the iPhone app
// bundles. Each address is written out so the build knows to ship the file, and each is read
// the first time a stack needs it.
const SPINE_FONT_FILES: Record<Exclude<SpineStyle, "plain">, () => Promise<Buffer>> = {
  engraved: () => readFile(join(process.cwd(), "src/assets/fonts/Cinzel-Bold.ttf")),
  tech: () => readFile(join(process.cwd(), "src/assets/fonts/Exo2-Bold.ttf")),
  condensed: () => readFile(join(process.cwd(), "src/assets/fonts/Oswald-SemiBold.ttf")),
  poster: () => readFile(join(process.cwd(), "src/assets/fonts/BebasNeue-Regular.ttf")),
  heavy: () => readFile(join(process.cwd(), "src/assets/fonts/Anton-Regular.ttf")),
  bookish: () => readFile(join(process.cwd(), "src/assets/fonts/LibreBaskerville-Bold.ttf")),
  rounded: () => readFile(join(process.cwd(), "src/assets/fonts/Fredoka-SemiBold.ttf")),
};
const spineFontFiles = new Map<SpineStyle, Promise<Buffer>>();

// The checkout card's typewriter (SIL Open Font License) and its rubber stamp (Apache License).
const TYPED_FONT_FILES = [
  { name: "Courier Prime", weight: 600 as const, read: () => readFile(join(process.cwd(), "src/assets/fonts/CourierPrime-Bold.woff")) },
  { name: "Courier Prime Ext", weight: 600 as const, read: () => readFile(join(process.cwd(), "src/assets/fonts/CourierPrime-Bold-ext.woff")) },
  { name: STAMPED, weight: 400 as const, read: () => readFile(join(process.cwd(), "src/assets/fonts/SpecialElite-Regular.woff")) },
];
let typedFontFiles: Promise<{ name: string; data: ArrayBuffer; weight: 400 | 600; style: "normal" }[]> | null = null;

function typedFonts() {
  typedFontFiles ??= Promise.all(TYPED_FONT_FILES.map(async ({ name, weight, read }) => ({ name, data: toArrayBuffer(await read()), weight, style: "normal" as const })));
  return typedFontFiles;
}

async function spineFonts(styles: readonly SpineStyle[]) {
  const wanted = [...new Set(styles)].filter((s): s is Exclude<SpineStyle, "plain"> => s !== "plain");
  return Promise.all(
    wanted.map(async (style) => {
      const file = spineFontFiles.get(style) ?? SPINE_FONT_FILES[style]();
      spineFontFiles.set(style, file);
      return { name: SPINE_FAMILY[style], data: toArrayBuffer(await file), weight: 600 as const, style: "normal" as const };
    }),
  );
}

// ---------------------------------------------------------------------------

/** The picture as a PNG response. The bookmark is one cut-out whatever the shape asked for. */
export async function renderReadingPicture(input: ReadingPictureInput, shape: QuoteCardShape, theme: QuoteCardTheme, plate: Bookplate | null = null): Promise<ImageResponse> {
  let drawing: Drawing;
  if (input.kind === "bookmark") drawing = bookmark(input.data, theme, await loadCover(input.data.book?.coverUrl ?? null), plate);
  else if (input.kind === "stack") drawing = stack(input.data, shape, theme, plate);
  else if (input.kind === "year_color") drawing = yearColor(input.data, shape, theme, plate);
  else if (input.kind === "checkout_card") drawing = checkoutCard(input.data, input.named, shape, theme, plate, input.theme ?? null);
  else if (input.kind === "reading_match") {
    const { loved, argument } = input.data;
    const [disputed, ...covers] = await Promise.all([argument?.coverUrl ?? null, ...(loved?.books ?? []).map((b) => b.coverUrl)].map(loadCover));
    drawing = readingMatch(input.data, input.named, shape, theme, covers, disputed);
  } else drawing = topShelf(input.data, shape, theme, await Promise.all(input.data.books.map((b) => loadCover(b.coverUrl))), plate);

  const [fonts, spines, typed] = await Promise.all([cardFonts(), spineFonts(drawing.spineFonts ?? []), drawing.typed ? typedFonts() : []]);
  return new ImageResponse(
    (
      <div style={{ display: "flex", width: "100%", height: "100%", fontFamily: "Fraunces", ...(drawing.background ? { backgroundImage: drawing.background } : {}) }}>{drawing.body}</div>
    ),
    { width: drawing.width, height: drawing.height, fonts: [...fonts, ...spines, ...typed], headers: { "Cache-Control": "private, no-store" } },
  );
}

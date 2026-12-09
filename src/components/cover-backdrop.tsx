import type { CSSProperties } from "react";
import { toneFor } from "@/components/ui/book-cover";
import { cn } from "@/lib/cn";

type BackdropBook = { title: string; cover_url: string | null };

/** A cover (or its placeholder tone) used purely as colour: callers blur it. */
function CoverWash({ book, className, style }: { book: BackdropBook; className?: string; style?: CSSProperties }) {
  if (book.cover_url) {
    // eslint-disable-next-line @next/next/no-img-element -- decorative, blurred to colour only
    return <img src={book.cover_url} alt="" className={cn("object-cover", className)} style={style} />;
  }
  const [from, to] = toneFor(book.title);
  return <div className={className} style={{ background: `linear-gradient(160deg, ${from}, ${to})`, ...style }} />;
}

// Fixed specks (no randomness, so server and client agree). x/y in %, size in px, delay in s.
const DUST = [
  [22, 12, 9, 0],
  [31, 34, 4, 3],
  [38, 8, 14, 6],
  [46, 26, 5, 1.5],
  [54, 16, 3, 4.5],
  [61, 40, 11, 2],
  [67, 10, 4, 7],
  [72, 30, 7, 5],
  [27, 52, 3, 8],
  [43, 46, 6, 2.5],
  [58, 58, 4, 9],
  [76, 50, 12, 3.5],
  [18, 30, 5, 6.5],
  [50, 4, 6, 8.5],
] as const;

/**
 * Lore-style backdrop: the book you're reading, blown up and blurred behind the page, with
 * the rest of your shelf glowing in along the bottom, a few drifting dust specks and fine grain.
 * Anchored to the content column so very wide screens don't push the light into empty corners.
 */
export function CoverBackdrop({ book, shelf = [] }: { book: BackdropBook; shelf?: BackdropBook[] }) {
  const glow = shelf.slice(0, 6);
  return (
    <div aria-hidden className="pointer-events-none fixed inset-0 -z-10 overflow-hidden bg-bg">
      <div className="relative mx-auto h-full max-w-[90rem]">
        <div
          className="absolute -top-48 left-1/2 h-[52rem] w-[min(120vw,84rem)] -translate-x-[58%]"
          style={{
            opacity: "var(--backdrop-opacity)",
            maskImage: "radial-gradient(closest-side, #000 35%, transparent)",
            WebkitMaskImage: "radial-gradient(closest-side, #000 35%, transparent)",
          }}
        >
          <CoverWash book={book} className="size-full scale-110 blur-[90px] saturate-150" />
        </div>

        <div
          className="absolute top-32 -right-24 size-[34rem] rounded-full blur-[140px]"
          style={{ background: "var(--glow-2)", opacity: "var(--glow-opacity)" }}
        />

        {glow.map((b, i) => (
          <div
            key={`${b.title}-${i}`}
            className="absolute -bottom-40 size-[28rem] overflow-hidden rounded-full blur-[100px] saturate-150"
            style={{ left: `${-6 + i * (100 / Math.max(glow.length, 1))}%`, opacity: "var(--shelf-glow-opacity)" }}
          >
            <CoverWash book={b} className="size-full" />
          </div>
        ))}

        {DUST.map(([x, y, size, delay]) => (
          <span
            key={`${x}-${y}`}
            className="absolute animate-dust rounded-full bg-[var(--dust)] motion-reduce:animate-none"
            style={{
              left: `${x}%`,
              top: `${y}%`,
              width: size,
              height: size,
              filter: size > 9 ? "blur(3px)" : "blur(1px)",
              animationDelay: `-${delay}s`,
            }}
          />
        ))}
      </div>
      <div className="absolute inset-0 bg-grain" />
      <div className="absolute inset-0 bg-[radial-gradient(140%_120%_at_50%_35%,transparent_60%,var(--bg))]" />
    </div>
  );
}

/** Same idea inside a card: the cover bleeding in from the left behind the text. */
export function CoverTint({ book }: { book: BackdropBook }) {
  return (
    <div
      aria-hidden
      className="absolute inset-0"
      style={{
        opacity: "var(--card-tint-opacity)",
        maskImage: "linear-gradient(90deg, #000, transparent 75%)",
        WebkitMaskImage: "linear-gradient(90deg, #000, transparent 75%)",
      }}
    >
      <CoverWash book={book} className="size-full scale-125 blur-2xl saturate-150" />
    </div>
  );
}

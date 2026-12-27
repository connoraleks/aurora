import type { ComponentProps, ReactNode } from "react";
import Link from "next/link";
import { MorphCover } from "@/components/cover-morph";
import { LitBook } from "@/components/ui/book-cover";
import type { ShelfLabel } from "@/domain/shelf-label";
import type { ShelfEdge, ShelfLook } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { BookGlow, CoverReflection, ShelfEdgeLabel, shelfProps, ThinName } from "./shelf-look";

/**
 * Covers standing on boards, as many to a row as fit: your bookcase and a club's library. Each
 * `<li>` in it starts with a `<ShelfPlank />` when the look has a shelf style.
 */
export function CoverShelf({ look, className, ...props }: { look?: Pick<ShelfLook, "shelf" | "back" | "edge"> | null } & ComponentProps<"ul">) {
  return (
    <ul
      className={cn(
        "cover-shelf grid grid-cols-3 gap-x-4 gap-y-7 sm:grid-cols-4 md:grid-cols-5 lg:grid-cols-6",
        look && look.shelf !== "none" && "shelved",
        className,
      )}
      data-shelf-tiles
      {...(look && shelfProps(look))}
      {...props}
    />
  );
}

/**
 * One book standing on the shelf: its cover, then its label on the shelf's edge. On a thin edge its
 * name or `below` stands under the cover instead (ShelfEdge), and with no shelf style (`edge` null)
 * `below`.
 */
export function ShelfTile({
  href,
  book,
  label,
  edge,
  glow = false,
  faded = false,
  below,
  overName = false,
  title,
  current = false,
}: {
  href: string;
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
  label: ShelfLabel;
  edge: ShelfEdge | null;
  /** What you're in the middle of lights up in its cover's own colors. */
  glow?: boolean;
  /** Out with somebody: it stands back a little. */
  faded?: boolean;
  below?: ReactNode;
  /** `below` matters more than the name, so it shows on a thin edge with names too. */
  overName?: boolean;
  /** What a pointer resting on it says, in place of its title and author. */
  title?: string;
  /** The book whose panel is open beside the shelf. */
  current?: boolean;
}) {
  return (
    <Link
      href={href}
      className={cn("group flex flex-col", edge !== "labels" && "gap-2")}
      title={title ?? `${book.title}${book.authors[0] ? ` by ${book.authors[0]}` : ""}`}
      aria-current={current || undefined}
    >
      <span className="shelf-stand relative block">
        {glow && <BookGlow title={book.title} src={book.cover_url} />}
        <LitBook className={cn("transition-transform duration-200 group-hover:-translate-y-1 group-focus-visible:-translate-y-1", faded && "opacity-(--faded)")}>
          <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
        </LitBook>
        {edge && <CoverReflection title={book.title} src={book.cover_url} />}
        <span aria-hidden className="shelf-shadow absolute inset-x-[8%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
      </span>
      {edge === "labels" ? <ShelfEdgeLabel label={label} named /> : edge === "names" && !overName ? <ThinName number={label.number} title={label.title} /> : below}
    </Link>
  );
}

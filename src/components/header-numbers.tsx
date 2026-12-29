import Link from "next/link";
import { behindHref } from "@/components/book-numbers";
import type { HeaderNumber, HeaderNumberOpens } from "@/domain/favorite-books";
import { formatCount } from "@/domain/words";

/** The numbers under the name, each a link to the books it counts, or to the trophies. */
export function HeaderNumbers({ numbers, base, year }: { numbers: HeaderNumber[]; /** /people/<username> */ base: string; /** This year, where the viewer is. */ year: number }) {
  if (numbers.length === 0) return null;
  const href: Record<HeaderNumberOpens, string> = {
    books: behindHref(`${base}/numbers`, { kind: "all" }, "all"),
    year: behindHref(`${base}/numbers`, { kind: "year", year }, "all"),
    reading: `${base}/reading`,
    trophies: `${base}/trophies`,
  };
  return (
    <ul className="flex flex-wrap gap-x-6 gap-y-3 pt-3 sm:gap-x-8">
      {numbers.map((n) => {
        const words = (
          <>
            <span className="font-page text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{formatCount(n.value)}</span>{" "}
            <span className="text-xs text-ink-muted underline-offset-2 group-hover:underline">{n.label}</span>
          </>
        );
        return (
          <li key={n.label}>
            {n.opens ? (
              <Link href={href[n.opens]} className="group flex flex-col">
                {words}
              </Link>
            ) : (
              <span className="flex flex-col">{words}</span>
            )}
          </li>
        );
      })}
    </ul>
  );
}

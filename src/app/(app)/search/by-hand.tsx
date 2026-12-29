import Link from "next/link";
import { byHandHref } from "@/domain/search";

/** Under what a search found: the way on when the book isn't there, and Google's credit when it's owed. */
export function BelowBooks({ q, google = false }: { q: string; google?: boolean }) {
  return (
    <>
      <Link href={byHandHref(q)} className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
        Can&apos;t find it? Add it by hand
      </Link>
      {google && (
        <p className="text-xs text-ink-faint">
          Some results powered by{" "}
          <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
            Google
          </a>
          .
        </p>
      )}
    </>
  );
}

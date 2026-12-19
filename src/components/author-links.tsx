import Link from "next/link";
import { Fragment } from "react";
import { authorHref } from "@/domain/author-search";

/** A book's authors, each name opening that author's page (their other books, yours first). */
export function AuthorLinks({ authors }: { authors: string[] }) {
  return authors.map((author, i) => (
    <Fragment key={`${author}-${i}`}>
      {i > 0 && ", "}
      <Link href={authorHref(author)} className="underline decoration-line-strong underline-offset-4 hover:text-ink">
        {author}
      </Link>
    </Fragment>
  ));
}

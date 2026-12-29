import { notFound } from "next/navigation";
import { BookNumbersView, NumbersBooksView, behindHref, numbersTitle, type Whose } from "@/components/book-numbers";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { isBookOrder, isNumbersChart, numbersGroup, scopeParam } from "@/domain/book-numbers";
import { loadBookNumbers } from "@/lib/book-numbers";
import { createClient } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

/** What both addresses of the page share: whose numbers, where the page lives and where Back goes. */
export interface NumbersPlace {
  viewerId: string;
  readerId: string;
  whose: Whose;
  /** /stats/numbers, or /people/<username>/numbers. */
  base: string;
  back: { href: string; label: string };
}

const one = (value: string | string[] | undefined): string | undefined =>
  typeof value === "string" ? value : undefined;

async function load(place: NumbersPlace, scope: string | undefined) {
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  const answer = await loadBookNumbers(supabase, place.viewerId, place.readerId, scope, timeZone);
  // Not somebody whose library you can see: there is no such page.
  if (!answer) notFound();
  return answer;
}

/** Your books in numbers, or a friend's: the page itself. */
export async function NumbersPage({
  place,
  query,
}: {
  place: NumbersPlace;
  query: Record<string, string | string[] | undefined>;
}) {
  const { numbers, datesShown } = await load(place, one(query.scope));
  const header = <PageHeader back={place.back} title={numbersTitle(place.whose)} />;
  if (numbers.all.books === 0 && numbers.years.length === 0) {
    return (
      <>
        {header}
        <EmptyState
          title="Nothing finished yet"
          action={
            place.whose.mine && (
              <ButtonLink href="/shelf" size="sm">
                Go to your library
              </ButtonLink>
            )
          }
        >
          {place.whose.mine
            ? "Finish a book and it is counted here: by rating, genre, author, decade and length."
            : `${place.whose.name} hasn't finished a book here yet.`}
        </EmptyState>
      </>
    );
  }
  return (
    <>
      {header}
      <BookNumbersView numbers={numbers} base={place.base} whose={place.whose} datesShown={datesShown} />
    </>
  );
}

/** The books behind one of the page's numbers. */
export async function NumbersBooksPage({
  place,
  query,
}: {
  place: NumbersPlace;
  query: Record<string, string | string[] | undefined>;
}) {
  const chart = one(query.in);
  const key = one(query.is) ?? "";
  const order = one(query.order);
  const { numbers } = await load(place, one(query.scope));
  const group = isNumbersChart(chart) ? numbersGroup(numbers, chart, key) : null;
  if (!group || !isNumbersChart(chart)) notFound();
  return (
    <>
      <PageHeader
        back={{ href: `${place.base}?scope=${scopeParam(numbers.scope)}`, label: numbersTitle(place.whose) }}
        title={group.heading}
        description={group.line}
      />
      <NumbersBooksView
        numbers={numbers}
        group={group}
        order={isBookOrder(order) ? order : "rating"}
        self={behindHref(place.base, numbers.scope, chart, key)}
        // One author's books lead on to everything they wrote.
        authorName={chart === "author" && key !== "new" ? group.label : null}
      />
    </>
  );
}

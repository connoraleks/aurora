import Link from "next/link";
import { ChipGroup } from "@/components/ui/chip-group";
import { menuChip, menuItem } from "@/components/ui/menu";
import type { TagCount } from "@/domain/book-tags";
import {
  KIND_LABELS,
  KINDS,
  STATUS_FILTERS,
  STATUS_TITLES,
  type BookcaseKind,
  type BookcaseStatus,
} from "@/domain/bookcase";
import { cn } from "@/lib/cn";

/** What narrows a bookcase: a status, only books or only comics, one of your tags. */
export interface LibraryFilter {
  status: BookcaseStatus | null;
  kind: BookcaseKind | null;
  tag: string | null;
}

/** The filters in use, by name: "Read", "Comics", "comfort reads". Empty when every book shows. */
export function filterNames(filter: LibraryFilter): string[] {
  return [
    filter.status && STATUS_TITLES[filter.status],
    filter.kind && KIND_LABELS[filter.kind],
    filter.tag,
  ].filter((name): name is string => !!name);
}

/**
 * The Filter half of the Library's options: which books show. Status and your own tags in
 * your Library; books or comics wherever a bookcase holds both. How the books look is View's
 * job. Matches the iPhone Library's options sheet.
 */
export function LibraryFilterPanel({
  filter,
  hrefFor,
  statuses = false,
  kinds = false,
  tags = [],
}: {
  filter: LibraryFilter;
  /** The page with this filter instead. */
  hrefFor: (filter: LibraryFilter) => string;
  /** Your own Library: narrow by status. */
  statuses?: boolean;
  /** The bookcase holds both books and comics. */
  kinds?: boolean;
  tags?: TagCount[];
}) {
  return (
    <>
      {statuses && (
        <ChipGroup label="Status">
          {([null, ...STATUS_FILTERS] as const).map((s) => (
            <Link
              key={s ?? "any"}
              role="menuitemradio"
              aria-checked={filter.status === s}
              href={hrefFor({ ...filter, status: s })}
              scroll={false}
              className={menuChip(filter.status === s)}
            >
              {s ? STATUS_TITLES[s] : "Any"}
            </Link>
          ))}
        </ChipGroup>
      )}
      {kinds && (
        <ChipGroup label="Books or comics">
          {([null, ...KINDS] as const).map((k) => (
            <Link
              key={k ?? "both"}
              role="menuitemradio"
              aria-checked={filter.kind === k}
              href={hrefFor({ ...filter, kind: k })}
              scroll={false}
              className={menuChip(filter.kind === k)}
            >
              {k ? KIND_LABELS[k] : "Both"}
            </Link>
          ))}
        </ChipGroup>
      )}
      {tags.length > 0 && (
        <ChipGroup label="Your tags">
          {[null, ...tags].map((t) => {
            const picked = filter.tag === (t?.tag ?? null);
            return (
              <Link
                key={t?.tag ?? ""}
                role="menuitemradio"
                aria-checked={picked}
                href={hrefFor({ ...filter, tag: t?.tag ?? null })}
                scroll={false}
                className={cn(menuChip(picked), "max-w-full")}
              >
                <span className="truncate">{t ? t.tag : "Any"}</span>{" "}
                {t && <span className="opacity-70">{t.books}</span>}
              </Link>
            );
          })}
        </ChipGroup>
      )}
      {filterNames(filter).length > 0 && (
        <div className="mt-1 border-t border-line pt-1">
          <Link
            role="menuitem"
            href={hrefFor({ status: null, kind: null, tag: null })}
            scroll={false}
            className={menuItem}
          >
            Clear filter
          </Link>
        </div>
      )}
    </>
  );
}

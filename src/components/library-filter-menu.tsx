import Link from "next/link";
import { ChipGroup } from "@/components/ui/chip-group";
import { menuChip, menuItem, toolButton, toolButtonOn } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";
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

/**
 * "Filter": which books show. Status and your own tags in your Library; books or comics
 * wherever a bookcase holds both. While something is on, the button turns cream and says
 * what. How the books look is View's job. Matches the iPhone Library's Filter sheet.
 */
export function LibraryFilterMenu({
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
  const names = [
    filter.status && STATUS_TITLES[filter.status],
    filter.kind && KIND_LABELS[filter.kind],
    filter.tag,
  ].filter(Boolean);
  const on = names.length > 0;
  return (
    <Popover
      ariaLabel={on ? `${names.join(", ")}: filter` : "Filter"}
      panelClassName="w-[min(20.5rem,calc(100vw-1rem))]"
      buttonClassName={on ? toolButtonOn : toolButton}
      label={
        <>
          <svg
            aria-hidden
            viewBox="0 0 20 20"
            className="size-4 max-[430px]:hidden"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.8"
            strokeLinecap="round"
          >
            <path d="M3 5.5h14M5.5 10h9M8 14.5h4" />
          </svg>
          <span className="max-w-[5.75rem] truncate min-[360px]:max-w-[7.5rem] sm:max-w-[12rem]">
            {on ? names.join(", ") : "Filter"}
          </span>
        </>
      }
    >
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
      {on && (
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
    </Popover>
  );
}

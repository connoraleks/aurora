import { toolButton, toolButtonOn } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";

/**
 * The bookcase's one options button and its panel: which books show, then how they look, all
 * on one page. (As two tabs, the Filter one was mostly empty.) It turns cream while a filter
 * is on. A profile with nothing to filter has only the second part. From a tablet's width up
 * each row's name sits beside its choices (ChipGroup), so nothing scrolls. Matches the iPhone
 * Library's options sheet.
 */
export function LibraryOptions({
  on,
  filter,
  view,
}: {
  /** The filters in use, by name. */
  on: string[];
  filter?: React.ReactNode;
  view: React.ReactNode;
}) {
  const what = filter ? "Filter and view" : "View";
  return (
    <Popover
      closeOnSubmit={false}
      panelClassName={
        filter
          ? "@container/options w-[min(20.5rem,calc(100vw-1rem))] md:w-[38.5rem] md:max-h-[80dvh]!"
          : "@container/options w-[min(20.5rem,calc(100vw-1rem))]"
      }
      ariaLabel={on.length ? `${what}, showing ${on.join(", ")}` : what}
      buttonClassName={on.length ? toolButtonOn : toolButton}
      label={
        <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
          <path d="M3 6.5h6M13 6.5h4M3 13.5h2M9 13.5h8" />
          <circle cx="11" cy="6.5" r="2" />
          <circle cx="7" cy="13.5" r="2" />
        </svg>
      }
    >
      {filter}
      {filter && <div aria-hidden className="mt-1 mb-0.5 shrink-0 border-t border-line" />}
      {view}
    </Popover>
  );
}

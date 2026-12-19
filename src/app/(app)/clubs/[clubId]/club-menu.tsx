import Link from "next/link";
import { MoreMenu, MoreMenuDivider } from "@/components/ui/more-menu";
import { menuHeading, menuItem } from "@/components/ui/menu";

/**
 * The club's ••• menu beside its name: every club action in one place, as on the iPhone app's
 * club page. Admins get the club's jobs (invite, choose a book, schedule, reports); everyone
 * gets Club settings. The rows on the page only open things; this menu is where you do things.
 */
export function ClubMenu({
  clubId,
  isAdmin,
  currentTitle,
  openReports,
}: {
  clubId: string;
  isAdmin: boolean;
  currentTitle: string | null;
  openReports: number;
}) {
  const base = `/clubs/${clubId}`;
  return (
    <MoreMenu label="Club options" className="border border-line bg-surface">
      {isAdmin && (
        <>
          <p className={menuHeading}>For the club</p>
          <Link role="menuitem" href={`${base}/people#invite`} className={menuItem}>
            Invite people
          </Link>
          {currentTitle ? (
            <>
              <Link role="menuitem" href={`/books/add?club=${clubId}&as=upcoming`} className={menuItem}>
                Add a book to Up next
              </Link>
              <Link role="menuitem" href={`/books/add?club=${clubId}&as=current`} className={menuItem}>
                Replace {currentTitle}…
              </Link>
            </>
          ) : (
            <Link role="menuitem" href={`/books/add?club=${clubId}`} className={menuItem}>
              Choose a book
            </Link>
          )}
          <Link role="menuitem" href={`${base}/meetings/new`} className={menuItem}>
            Schedule a meeting
          </Link>
          <Link role="menuitem" href={`${base}/polls`} className={menuItem}>
            Start a poll
          </Link>
          <MoreMenuDivider />
        </>
      )}
      <Link role="menuitem" href={`${base}/settings`} className={menuItem}>
        Club settings
      </Link>
      {isAdmin && (
        <Link role="menuitem" href={`${base}/reports`} className={menuItem}>
          Reports{openReports ? ` (${openReports})` : ""}
        </Link>
      )}
    </MoreMenu>
  );
}

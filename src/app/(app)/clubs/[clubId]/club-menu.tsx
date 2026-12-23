"use client";

import { useState } from "react";
import Link from "next/link";
import { ReportForm } from "@/components/report-button";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";
import { menuHeading, menuItem } from "@/components/ui/menu";

/**
 * The club's ••• menu beside its name: every club action in one place, as on the iPhone app's
 * club page. Admins get the club's jobs (invite, choose a book, schedule, reports); everyone
 * can start a poll and gets Club settings, and members who aren't admins get Report club, as on iPhone (an admin
 * can fix the club from settings instead). The rows on the page only open things; this menu is
 * where you do things.
 *
 * It sits in the club header's top-right corner; the report form opens under the header.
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
  const [reporting, setReporting] = useState(false);
  return (
    <>
      <div className="absolute top-0 right-0">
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
            </>
          )}
          {/* Any member can ask the club something. */}
          <Link role="menuitem" href={`${base}/polls#new`} className={menuItem}>
            Start a poll
          </Link>
          <MoreMenuDivider />
          <Link role="menuitem" href={`${base}/settings`} className={menuItem}>
            Club settings
          </Link>
          {isAdmin && (
            <Link role="menuitem" href={`${base}/reports`} className={menuItem}>
              Reports{openReports ? ` (${openReports})` : ""}
            </Link>
          )}
          {!isAdmin && (
            <>
              <MoreMenuDivider />
              <MoreMenuItem danger onSelect={() => setReporting(true)}>
                Report club
              </MoreMenuItem>
            </>
          )}
        </MoreMenu>
      </div>
      {reporting && (
        <div className="pb-6">
          <ReportForm subjectType="club" subjectId={clubId} onCancel={() => setReporting(false)} />
        </div>
      )}
    </>
  );
}

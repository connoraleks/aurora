"use client";

import type { ReactNode } from "react";
import { APP_STORE_URL } from "@/domain/site";

/**
 * The App Store link on an invite page (iPhone). Tapping it also copies the invite link, so a
 * person who installs the app can tap "Paste invite" on its sign-in screen instead of going
 * back to the chat to find the link. The page says so next to the link.
 */
export function AppStoreInviteLink({ code, className, children }: { code: string; className?: string; children: ReactNode }) {
  function copyInvite() {
    // Inside the tap, so Safari allows it; if it's refused the link still opens the App Store.
    void navigator.clipboard?.writeText(`${window.location.origin}/join/${code}`).catch(() => {});
  }
  return (
    <a href={APP_STORE_URL} onClick={copyInvite} className={className}>
      {children}
    </a>
  );
}

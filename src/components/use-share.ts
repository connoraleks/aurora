"use client";

import { useState } from "react";

/** The address of a page here, as somebody else needs it. */
export const linkTo = (path: string): string => new URL(path, window.location.origin).toString();

/** Something to send: a page's link with its title, or words. */
export type Shared = { title: string; url: string } | { text: string };

/**
 * Sends something with the system's share sheet, or copies it where there is none. Closing the
 * sheet without sharing copies nothing.
 */
export async function shareOrCopy(what: Shared): Promise<"shared" | "closed" | "copied"> {
  if (navigator.share) {
    try {
      await navigator.share(what);
      return "shared";
    } catch (error) {
      if (error instanceof DOMException && error.name === "AbortError") return "closed";
      // Not allowed here: copy instead.
    }
  }
  await navigator.clipboard?.writeText("url" in what ? what.url : what.text);
  return "copied";
}

/** `shareOrCopy` for a button; `copied` says so for a moment. `what` is asked when it is tapped. */
export function useShare(what: () => Shared) {
  const [copied, setCopied] = useState(false);
  async function share() {
    if ((await shareOrCopy(what())) !== "copied") return;
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }
  return { copied, share };
}

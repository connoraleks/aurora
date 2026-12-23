"use client";

import { useState } from "react";
import Link from "next/link";
import { menuItem } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";
import { buttonClasses } from "@/components/ui/button";

/**
 * "Share" at the top of a book's page: recommend it to a friend here in Book Worms, or send its
 * link anywhere else (the system share sheet on phones, a copied link elsewhere). The iPhone app's
 * Share menu has the same two rows.
 */
export function ShareBookMenu({ bookId, title }: { bookId: string; title: string }) {
  const [copied, setCopied] = useState(false);
  async function shareLink() {
    const url = new URL(`/books/${bookId}`, window.location.origin).toString();
    if (navigator.share) {
      try {
        await navigator.share({ title, url });
        return;
      } catch (error) {
        // Closed without sharing: nothing to copy. Not allowed here: copy instead.
        if (error instanceof DOMException && error.name === "AbortError") return;
      }
    }
    await navigator.clipboard?.writeText(url);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }
  return (
    <Popover label={<span aria-live="polite">{copied ? "Link copied" : "Share"}</span>} buttonClassName={buttonClasses({ size: "sm", variant: "secondary" })} menu panelClassName="w-60">
      <Link role="menuitem" href={`/books/${bookId}/share`} className={menuItem}>
        Recommend to a friend
      </Link>
      <button type="button" role="menuitem" data-menu-close onClick={shareLink} className={menuItem}>
        Share link
      </button>
    </Popover>
  );
}

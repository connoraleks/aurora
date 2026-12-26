"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";

/** Shares a page (the system share sheet on phones) or copies its link; `copied` says so for a moment. */
export function useShareLink(path: string, title: string) {
  const [copied, setCopied] = useState(false);
  async function share() {
    const url = new URL(path, window.location.origin).toString();
    if (navigator.share) {
      try {
        await navigator.share({ title, url });
        return;
      } catch {
        // Cancelled, or not allowed here: fall back to copying.
      }
    }
    await navigator.clipboard?.writeText(url);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }
  return { copied, share };
}

/** A button for useShareLink. */
export function ShareLinkButton({
  path,
  title,
  label = "Share",
  variant = "secondary",
}: {
  path: string;
  title: string;
  label?: string;
  variant?: "primary" | "secondary";
}) {
  const { copied, share } = useShareLink(path, title);
  return (
    <Button size="sm" variant={variant} onClick={share}>
      {copied ? "Link copied" : label}
    </Button>
  );
}

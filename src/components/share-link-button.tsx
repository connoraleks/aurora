"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";

/** Share a page (the system share sheet on phones) or copy its link. */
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
  return (
    <Button size="sm" variant={variant} onClick={share}>
      {copied ? "Link copied" : label}
    </Button>
  );
}

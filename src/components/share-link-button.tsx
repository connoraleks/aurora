"use client";

import { Button } from "@/components/ui/button";
import { linkTo, useShare } from "@/components/use-share";

/** Shares a page (the system share sheet on phones) or copies its link; `copied` says so for a moment. */
export const useShareLink = (path: string, title: string) => useShare(() => ({ title, url: linkTo(path) }));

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

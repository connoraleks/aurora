"use client";

import { useState, type ReactNode } from "react";
import { Avatar } from "@/components/ui/avatar";
import { cn } from "@/lib/cn";

const sizes = { sm: "size-10", md: "size-14", lg: "size-20 text-2xl", fill: "size-full" } as const;

/**
 * An author's photo from Open Library, or their initials when there isn't one (it answers 404).
 * `instead` is what to show in place of the initials.
 */
export function AuthorPhoto({
  name,
  src,
  size = "sm",
  instead,
  className,
}: {
  name: string;
  src?: string | null;
  size?: keyof typeof sizes;
  instead?: ReactNode;
  className?: string;
}) {
  const [failed, setFailed] = useState<string | null>(null);
  if (!src || failed === src) return instead ?? <Avatar name={name} className={cn(sizes[size], className)} />;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- a small remote photo; initials when it fails
    <img
      // One that failed before this page came alive never tells onError.
      ref={(img) => {
        if (img?.complete && img.naturalWidth === 0) setFailed(src);
      }}
      src={src}
      alt={name}
      loading="lazy"
      referrerPolicy="no-referrer"
      onError={() => setFailed(src)}
      className={cn("shrink-0 rounded-full object-cover", sizes[size], className)}
    />
  );
}

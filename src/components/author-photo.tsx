"use client";

import { useState } from "react";
import { Avatar } from "@/components/ui/avatar";
import { cn } from "@/lib/cn";

const sizes = { sm: "size-10", md: "size-14", lg: "size-20 text-2xl" } as const;

/** An author's photo from Open Library, or their initials when there isn't one (it answers 404). */
export function AuthorPhoto({ name, src, size = "sm", className }: { name: string; src?: string | null; size?: keyof typeof sizes; className?: string }) {
  const [failed, setFailed] = useState<string | null>(null);
  if (!src || failed === src) return <Avatar name={name} className={cn(sizes[size], className)} />;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- a small remote photo; initials when it fails
    <img
      src={src}
      alt={name}
      loading="lazy"
      referrerPolicy="no-referrer"
      onError={() => setFailed(src)}
      className={cn("shrink-0 rounded-full object-cover", sizes[size], className)}
    />
  );
}

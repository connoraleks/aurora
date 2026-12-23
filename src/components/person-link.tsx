import type { ReactNode } from "react";
import Link from "next/link";
import { Avatar } from "@/components/ui/avatar";
import { cn } from "@/lib/cn";

interface Who {
  username: string;
  display_name: string;
  avatar_url?: string | null;
}

/**
 * Anything that stands for a person opens their profile: wrap their photo and name in this.
 * Someone whose profile is gone (or hidden by a block) keeps the same look without the link.
 */
export function PersonLink({ username, className, children }: { username?: string | null; className?: string; children: ReactNode }) {
  if (!username) return <span className={className}>{children}</span>;
  return (
    <Link href={`/people/${username}`} className={cn("hover:text-accent", className)}>
      {children}
    </Link>
  );
}

/**
 * A person's photo that opens their profile, beside a name that links there too. Screen readers
 * and the Tab key skip it, so the person isn't announced or stopped at twice (as BookCoverLink).
 */
export function PersonPhotoLink({
  person,
  name,
  size = "sm",
  ring = false,
  className,
}: {
  person: Who | null | undefined;
  name: string;
  size?: "sm" | "md";
  /** For photos that overlap. */
  ring?: boolean;
  className?: string;
}) {
  const photo = <Avatar name={person?.display_name ?? name} src={person?.avatar_url} size={size} className={ring ? "ring-2 ring-bg" : undefined} />;
  if (!person) return <span className={cn("shrink-0", className)}>{photo}</span>;
  return (
    <Link href={`/people/${person.username}`} className={cn("shrink-0 self-start rounded-full", className)} tabIndex={-1} aria-hidden>
      {photo}
    </Link>
  );
}

"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useBadges } from "@/components/notification-badges";
import { cn } from "@/lib/cn";

// Four sections. Stats lives behind Home's "This week" and your profile, so it lights up Home.
const links = [
  { href: "/home", label: "Home" },
  { href: "/shelf", label: "Library" },
  { href: "/clubs", label: "Clubs" },
  { href: "/friends", label: "Friends" },
] as const;

/** `me` is your username: your own profile (opened from your photo) lights up no tab. */
export function NavLinks({ mobile = false, me }: { mobile?: boolean; me?: string }) {
  const pathname = usePathname();
  const badges = useBadges();
  // A dot, no number, when something in that section is unread.
  const dot = (href: string) =>
    (href === "/clubs" && Object.values(badges.clubs).some((n) => n > 0)) || (href === "/friends" && badges.friends > 0);
  return (
    <ul className={cn("glass flex rounded-full p-1 shadow-md", mobile ? "justify-between" : "gap-0.5")}>
      {links.map((link) => {
        const active =
          pathname === link.href ||
          pathname.startsWith(`${link.href}/`) ||
          (link.href === "/home" && pathname.startsWith("/stats")) ||
          (link.href === "/shelf" && pathname.startsWith("/books/")) ||
          (link.href === "/friends" && pathname.startsWith("/people/") && !isOwnProfile(pathname, me));
        return (
          <li key={link.href}>
            <Link
              href={link.href}
              aria-current={active ? "page" : undefined}
              className={cn(
                "relative block rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
                mobile && "px-3 py-2",
                active ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {link.label}
              {dot(link.href) && (
                <span aria-label="(new)" className="absolute top-1 right-1.5 size-2 rounded-full bg-accent ring-2 ring-bg" />
              )}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function isOwnProfile(pathname: string, me: string | undefined) {
  if (!me) return false;
  const own = `/people/${me}`;
  return pathname === own || pathname.startsWith(`${own}/`);
}

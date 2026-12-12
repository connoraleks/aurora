"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { cn } from "@/lib/cn";

// Phase 1 IA.
const links = [
  { href: "/home", label: "Home" },
  { href: "/shelf", label: "Library" },
  { href: "/stats", label: "Stats" },
  { href: "/clubs", label: "Clubs" },
  { href: "/friends", label: "Friends" },
] as const;

export function NavLinks({ mobile = false }: { mobile?: boolean }) {
  const pathname = usePathname();
  return (
    <ul className={cn("glass flex rounded-full p-1 shadow-md", mobile ? "justify-between" : "gap-0.5")}>
      {links.map((link) => {
        const active =
          pathname === link.href ||
          pathname.startsWith(`${link.href}/`) ||
          (link.href === "/shelf" && pathname.startsWith("/books/")) ||
          (link.href === "/friends" && pathname.startsWith("/people/"));
        return (
          <li key={link.href}>
            <Link
              href={link.href}
              aria-current={active ? "page" : undefined}
              className={cn(
                "block rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
                mobile && "px-3 py-2",
                active ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {link.label}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

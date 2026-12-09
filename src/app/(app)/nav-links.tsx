"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { cn } from "@/lib/cn";

// Phase 1 IA. "Friends" arrives with the friends work.
const links = [
  { href: "/home", label: "Home" },
  { href: "/shelf", label: "Shelf" },
  { href: "/clubs", label: "Clubs" },
] as const;

export function NavLinks({ mobile = false }: { mobile?: boolean }) {
  const pathname = usePathname();
  return (
    <ul className={cn("flex", mobile ? "justify-around py-2" : "gap-1")}>
      {links.map((link) => {
        const active =
          pathname === link.href ||
          pathname.startsWith(`${link.href}/`) ||
          (link.href === "/shelf" && pathname.startsWith("/books/"));
        return (
          <li key={link.href}>
            <Link
              href={link.href}
              aria-current={active ? "page" : undefined}
              className={cn(
                "block rounded-md px-3 py-2 text-sm font-medium transition-colors",
                active ? "bg-surface-sunken text-ink" : "text-ink-muted hover:text-ink",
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

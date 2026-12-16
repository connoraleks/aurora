"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { GearIcon } from "@/components/account-menu";
import { cn } from "@/lib/cn";

/**
 * The header gear, next to the bell: Settings one tap from any page. You stays your
 * profile; this is the quick way in (Connor, 2026-12-15).
 */
export function SettingsLink() {
  const pathname = usePathname();
  const active = pathname === "/settings";
  return (
    <Link
      href="/settings"
      aria-label="Settings"
      aria-current={active ? "page" : undefined}
      className={cn(
        "grid size-(--icon-target) place-items-center rounded-full text-ink-muted transition-colors hover:text-ink",
        active && "text-ink",
      )}
    >
      <GearIcon className="size-(--icon-glyph)" />
    </Link>
  );
}

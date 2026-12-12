import Link from "next/link";
import { cn } from "@/lib/cn";

/** Library's two views: the reader's own books, and suggestions for what to read next. */
export function LibraryTabs({ active }: { active: "books" | "discover" }) {
  const tabs = [
    { id: "books", href: "/shelf", label: "My books" },
    { id: "discover", href: "/shelf/discover", label: "Discover" },
  ] as const;
  return (
    <nav aria-label="Library" className="mb-6">
      <ul className="glass inline-flex rounded-full p-1">
        {tabs.map((t) => (
          <li key={t.id}>
            <Link
              href={t.href}
              aria-current={active === t.id ? "page" : undefined}
              className={cn(
                "block rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
                active === t.id ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {t.label}
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}

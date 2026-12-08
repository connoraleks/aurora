import type { Metadata } from "next";
import Link from "next/link";
import { Badge } from "@/components/ui/badge";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { getMyClubs } from "@/lib/data";

export const metadata: Metadata = { title: "Clubs" };

export default async function ClubsPage() {
  const clubs = await getMyClubs();
  return (
    <>
      <PageHeader title="Clubs" actions={<ButtonLink href="/clubs/new">New club</ButtonLink>} />
      {clubs.length === 0 ? (
        <EmptyState title="You're not in any clubs yet">
          Start one, or ask a friend for their club&rsquo;s invite link.
        </EmptyState>
      ) : (
        <ul className="grid gap-4 sm:grid-cols-2">
          {clubs.map((club) => (
            <li key={club.id}>
              <Link
                href={`/clubs/${club.id}`}
                className="flex h-full flex-col gap-2 rounded-lg border border-line bg-surface p-5 shadow-sm transition-colors hover:border-line-strong"
              >
                <span className="flex items-center justify-between gap-2">
                  <span className="font-display text-lg font-semibold">{club.name}</span>
                  {club.role !== "member" && <Badge tone="accent">{club.role}</Badge>}
                </span>
                {club.description && <span className="line-clamp-2 text-sm text-ink-muted">{club.description}</span>}
                <span className="mt-auto text-sm text-ink-faint">
                  {club.member_count} {club.member_count === 1 ? "member" : "members"}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { Badge } from "@/components/ui/badge";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { getMyClubs, getMyProfile } from "@/lib/data";

export const metadata: Metadata = { title: "Home" };

function greeting() {
  const h = new Date().getHours();
  return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
}

export default async function HomePage() {
  const [profile, clubs] = await Promise.all([getMyProfile(), getMyClubs()]);
  const firstName = profile?.display_name.split(" ")[0] ?? "reader";

  return (
    <>
      <PageHeader eyebrow="Home" title={`${greeting()}, ${firstName}`} description="Here's what your clubs are up to." />

      <div className="grid gap-6 lg:grid-cols-[2fr_1fr]">
        <Card>
          <CardHeader>
            <CardTitle>Your clubs</CardTitle>
            <ButtonLink href="/clubs/new" variant="secondary" size="sm">
              New club
            </ButtonLink>
          </CardHeader>
          <CardBody>
            {clubs.length === 0 ? (
              <EmptyState
                title="No clubs yet"
                action={
                  <ButtonLink href="/clubs/new" size="sm">
                    Start a club
                  </ButtonLink>
                }
              >
                Start one for your friends, or open an invite link someone sent you.
              </EmptyState>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {clubs.map((club) => (
                  <li key={club.id}>
                    <Link href={`/clubs/${club.id}`} className="flex items-center justify-between gap-4 rounded-md py-3 hover:text-accent">
                      <span className="font-medium">{club.name}</span>
                      <span className="flex items-center gap-2 text-sm text-ink-muted">
                        {club.role !== "member" && <Badge tone="accent">{club.role}</Badge>}
                        {club.member_count} {club.member_count === 1 ? "member" : "members"}
                      </span>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </CardBody>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Currently reading</CardTitle>
          </CardHeader>
          <CardBody>
            <EmptyState title="Nothing on the go">
              Progress logging for paper, ebooks and audiobooks is coming next.
            </EmptyState>
          </CardBody>
        </Card>
      </div>
    </>
  );
}

import { Fragment } from "react";
import Link from "next/link";
import { PersonLink, PersonPhotoLink } from "@/components/person-link";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import {
  SUPERLATIVE_DAYS,
  SUPERLATIVE_TITLES,
  superlativeReason,
  superlativesNote,
  type ClubSuperlatives,
} from "@/domain/club-superlatives";

export interface SuperlativePerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/**
 * The club's titles for its last 90 days, on the club's page. Nothing shows while they're
 * off, except a quiet line that tells the owner and admins they exist.
 */
export function ClubSuperlativesCard({
  state,
  people,
  viewerId,
  clubId,
}: {
  state: ClubSuperlatives;
  people: Map<string, SuperlativePerson>;
  viewerId: string | null;
  clubId: string;
}) {
  if (!state.enabled) {
    if (!state.canEdit) return null;
    return (
      <p className="glass rounded-2xl p-card text-sm text-ink-muted">
        Superlatives are off. They hand out a few friendly titles, like {SUPERLATIVE_TITLES.talker} and {SUPERLATIVE_TITLES.page_turner}.{" "}
        <Link href={`/clubs/${clubId}/settings#superlatives`} className="tap-target font-medium text-ink underline underline-offset-4 hover:text-accent">
          Turn on superlatives
        </Link>
      </p>
    );
  }
  // A holder whose profile is gone is left out with their title.
  const titles = state.titles
    .map((title) => ({ title, holders: title.holders.flatMap((id) => people.get(id) ?? []) }))
    .filter((row) => row.holders.length === row.title.holders.length);
  const note = superlativesNote({ ...state, titles: titles.map((row) => row.title) });
  return (
    <Card>
      <CardHeader>
        <CardTitle>Superlatives</CardTitle>
        <span className="text-xs text-ink-faint">Last {SUPERLATIVE_DAYS} days</span>
      </CardHeader>
      <CardBody className="pt-1">
        {note ? (
          <p className="text-sm text-ink-muted">{note}</p>
        ) : (
          <ul className="grid grid-cols-1 gap-x-6 gap-y-4 sm:grid-cols-2 lg:grid-cols-3">
            {titles.map(({ title, holders }) => {
              return (
                <li key={title.key} className="flex items-center gap-3">
                  <span aria-hidden className="flex shrink-0 -space-x-2">
                    {holders.map((p) => (
                      <PersonPhotoLink key={p.id} person={p} name={p.display_name} size="md" ring />
                    ))}
                  </span>
                  <span className="flex min-w-0 flex-col">
                    <span className="font-display text-base font-semibold tracking-tight text-ink">{SUPERLATIVE_TITLES[title.key]}</span>
                    <span className="text-sm text-ink">
                      {holders.map((p, i) => (
                        <Fragment key={p.id}>
                          {i > 0 && " and "}
                          <PersonLink username={p.username} className="tap-target">
                            {p.id === viewerId ? "You" : p.display_name}
                          </PersonLink>
                        </Fragment>
                      ))}
                    </span>
                    <span className="text-xs text-ink-muted">{superlativeReason(title)}</span>
                  </span>
                </li>
              );
            })}
          </ul>
        )}
      </CardBody>
    </Card>
  );
}

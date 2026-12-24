"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { inviteStateLabel, type ClubInviteOption, type PendingClubInvite } from "@/domain/club-invites";
import { cancelClubInviteAction, inviteToClubAction, searchInviteOptionsAction } from "../actions";

/**
 * Invite people who are already on Book Worms: your friends are listed, and anyone else can be
 * found by name. They get a notification and accept or decline under Clubs.
 */
export function InvitePeople({
  clubId,
  friends,
  pending,
}: {
  clubId: string;
  friends: ClubInviteOption[];
  pending: PendingClubInvite[];
}) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<ClubInviteOption[]>([]);
  const [searching, setSearching] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sending, setSending] = useState<string | null>(null);
  const [, startTransition] = useTransition();
  const latest = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => () => void (timer.current && clearTimeout(timer.current)), []);

  function search(value: string) {
    setQuery(value);
    if (timer.current) clearTimeout(timer.current);
    const q = value.trim();
    const ticket = ++latest.current;
    if (q.length < 2) {
      setSearching(false);
      return;
    }
    setSearching(true);
    timer.current = setTimeout(async () => {
      const results = await searchInviteOptionsAction(clubId, q);
      if (ticket === latest.current) {
        setFound(results);
        setSearching(false);
      }
    }, 250);
  }

  const typed = query.trim().length >= 2;
  // The waiting list is always fresh (it reloads after an invite or a cancel); search results
  // may be a moment old, so "Invited" follows the waiting list.
  const waiting = new Set(pending.map((i) => i.invitee_id));
  const options = (typed ? found : friends).map((p): ClubInviteOption =>
    waiting.has(p.id) ? { ...p, state: "invited" } : p.state === "invited" ? { ...p, state: "can_invite" } : p,
  );

  function invite(person: ClubInviteOption) {
    setError(null);
    setSending(person.id);
    startTransition(async () => {
      const result = await inviteToClubAction(clubId, person.id);
      setSending(null);
      if (result.error) setError(result.error);
    });
  }

  return (
    <div className="flex flex-col gap-3">
      <p className="text-sm text-ink-muted">Pick a friend or find someone by name. They&apos;ll get an invite to accept or decline.</p>
      <Input
        type="search"
        value={query}
        onChange={(e) => search(e.target.value)}
        placeholder="Search by name or username"
        aria-label="Search people to invite"
        autoComplete="off"
      />
      {error && <Alert tone="danger">{error}</Alert>}
      {options.length === 0 ? (
        <p className="text-sm text-ink-muted">
          {searching
            ? "Searching…"
            : typed
              ? "Nobody found by that name. If they're not on Book Worms yet, send them the link below."
              : "Add friends and they'll show up here. You can also search for anyone by name."}
        </p>
      ) : (
        <ul className="flex max-h-72 flex-col divide-y divide-line overflow-y-auto" aria-busy={searching}>
          {options.map((person) => {
            const label = inviteStateLabel(person.state);
            return (
              <li key={person.id} className="flex items-center gap-3 py-2">
                <Avatar name={person.display_name} src={person.avatar_url} size="sm" />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="truncate text-sm font-medium">{person.display_name}</span>
                  <span className="truncate text-xs text-ink-faint">
                    @{person.username}
                    {person.is_friend && typed ? " · friend" : ""}
                  </span>
                </span>
                {label ? (
                  <span className="shrink-0 text-xs text-ink-faint">{label}</span>
                ) : (
                  <Button size="sm" variant="secondary" disabled={sending !== null} onClick={() => invite(person)}>
                    {sending === person.id ? "Inviting…" : "Invite"}
                  </Button>
                )}
              </li>
            );
          })}
        </ul>
      )}

      {pending.length > 0 && (
        <div className="flex flex-col gap-1">
          <h3 className="text-xs font-semibold uppercase tracking-wider text-ink-faint">Waiting for an answer</h3>
          <ul className="flex flex-col divide-y divide-line">
            {pending.map((invite) => (
              <li key={invite.id} className="flex items-center gap-3 py-2">
                <Avatar name={invite.display_name} src={invite.avatar_url} size="sm" />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="truncate text-sm font-medium">{invite.display_name}</span>
                  <span className="truncate text-xs text-ink-faint">@{invite.username}</span>
                </span>
                <form action={cancelClubInviteAction}>
                  <input type="hidden" name="inviteId" value={invite.id} />
                  <input type="hidden" name="clubId" value={clubId} />
                  <Button size="sm" variant="ghost" edge="end" type="submit">
                    Cancel
                  </Button>
                </form>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}

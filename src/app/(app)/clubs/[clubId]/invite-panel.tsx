"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { formatInviteCode } from "@/domain/invites";
import type { ClubInviteOption, PendingClubInvite } from "@/domain/club-invites";
import { CLUB_SHARE } from "@/domain/club-showing";
import { dayKey, shortDay } from "@/domain/days";
import type { ClubDetail } from "@/lib/data";
import { createInviteAction, revokeInviteAction, type FormState } from "../actions";
import { InvitePeople } from "./invite-people";

export function InvitePanel({
  clubId,
  invites,
  canGrantAdmin,
  friends,
  pending: waiting,
  timeZone,
}: {
  clubId: string;
  invites: ClubDetail["invites"];
  canGrantAdmin: boolean;
  friends: ClubInviteOption[];
  pending: PendingClubInvite[];
  /** The viewer's, for the day a link stops working. */
  timeZone: string;
}) {
  const [state, action, pending] = useActionState<FormState, FormData>(createInviteAction, {});
  const [copied, setCopied] = useState<string | null>(null);

  async function copy(code: string) {
    await navigator.clipboard.writeText(`${window.location.origin}/join/${code}`);
    setCopied(code);
    setTimeout(() => setCopied(null), 2000);
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Invite people</CardTitle>
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        <InvitePeople clubId={clubId} friends={friends} pending={waiting} />
        <div className="flex flex-col gap-1 border-t border-line pt-4">
          <h3 className="text-sm font-semibold">Invite with a link</h3>
          <p className="text-sm text-ink-muted">For people who aren&apos;t on Book Worms yet. Anyone with the link can join.</p>
        </div>
        {state.error && <Alert tone="danger">{state.error}</Alert>}
        <form action={action} className="flex flex-wrap items-end gap-2">
          <input type="hidden" name="clubId" value={clubId} />
          <label className="flex flex-col gap-1 text-xs text-ink-muted">
            Role
            <select name="role" className="h-8 rounded-md border border-line bg-surface px-2 text-sm text-ink">
              <option value="member">Member</option>
              {canGrantAdmin && <option value="admin">Admin</option>}
            </select>
          </label>
          <label className="flex flex-col gap-1 text-xs text-ink-muted">
            Expires in
            <select name="days" defaultValue="7" className="h-8 rounded-md border border-line bg-surface px-2 text-sm text-ink">
              <option value="1">1 day</option>
              <option value="7">7 days</option>
              <option value="30">30 days</option>
              <option value="90">90 days</option>
            </select>
          </label>
          <Button type="submit" size="sm" disabled={pending}>
            {pending ? "Creating…" : "New link"}
          </Button>
        </form>

        {invites.length === 0 ? (
          <p className="text-sm text-ink-muted">No active links.</p>
        ) : (
          <ul className="flex flex-col divide-y divide-line">
            {invites.map((invite) => (
              <li key={invite.id} className="flex flex-col gap-2 py-3">
                <div className="flex items-center justify-between gap-2">
                  <code className="font-mono text-sm tracking-wider">{formatInviteCode(invite.code)}</code>
                  {invite.role === "admin" && <Badge tone="warning">admin</Badge>}
                </div>
                <div className="flex items-center justify-between gap-2 text-xs text-ink-faint">
                  <span>
                    {invite.for_share && `${CLUB_SHARE.listed} · `}
                    {invite.use_count}/{invite.max_uses ?? "∞"} used · expires{" "}
                    {shortDay(dayKey(invite.expires_at, timeZone))}
                  </span>
                  <span className="flex gap-1">
                    <Button size="sm" variant="ghost" onClick={() => copy(invite.code)}>
                      {copied === invite.code ? "Copied" : "Copy link"}
                    </Button>
                    <form action={revokeInviteAction}>
                      <input type="hidden" name="inviteId" value={invite.id} />
                      <input type="hidden" name="clubId" value={clubId} />
                      <Button size="sm" variant="ghost" edge="end" type="submit">
                        Revoke
                      </Button>
                    </form>
                  </span>
                </div>
              </li>
            ))}
          </ul>
        )}
      </CardBody>
    </Card>
  );
}

"use client";

import Link from "next/link";
import { useState } from "react";
import { Avatar } from "@/components/ui/avatar";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/field";
import type { ChatPerson } from "@/domain/chat";
import { matchFriends } from "@/domain/friend-status";

export function FriendPicker({ friends }: { friends: ChatPerson[] }) {
  const [query, setQuery] = useState("");
  const shown = query.trim().length >= 2 ? matchFriends(friends, query) : friends;
  return (
    <div className="flex flex-col gap-4">
      <Input type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search your friends" aria-label="Search your friends" autoComplete="off" />
      {shown.length === 0 ? (
        <p className="text-sm text-ink-muted">None of your friends match that.</p>
      ) : (
        <Card className="overflow-hidden">
          <ul className="flex flex-col divide-y divide-line">
            {shown.map((f) => (
              <li key={f.id}>
                {/* Not loaded ahead: opening it is what makes the conversation. */}
                <Link href={`/messages/with/${f.username}`} prefetch={false} className="flex min-h-14 items-center gap-3 px-card py-2.5 hover:bg-surface-sunken focus-visible:-outline-offset-2">
                  <Avatar name={f.display_name} src={f.avatar_url} />
                  <span className="flex min-w-0 flex-col">
                    <span className="truncate text-sm font-medium text-ink">{f.display_name}</span>
                    <span className="truncate text-xs text-ink-faint">@{f.username}</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </Card>
      )}
    </div>
  );
}

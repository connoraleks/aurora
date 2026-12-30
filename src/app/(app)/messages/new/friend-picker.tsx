"use client";

import Link from "next/link";
import { PersonName } from "@/components/person-name";
import { usePickFriend } from "@/components/pick-friend";
import { Avatar } from "@/components/ui/avatar";
import { Card } from "@/components/ui/card";
import type { ChatPerson } from "@/domain/chat";

export function FriendPicker({ friends }: { friends: ChatPerson[] }) {
  const { box, shown, none } = usePickFriend(friends);
  return (
    <div className="flex flex-col gap-4">
      {box}
      {none || (
        <Card className="overflow-hidden">
          <ul className="flex flex-col divide-y divide-line">
            {shown.map((f) => (
              <li key={f.id}>
                {/* Not loaded ahead: opening it is what makes the conversation. */}
                <Link href={`/messages/with/${f.username}`} prefetch={false} className="flex min-h-14 items-center gap-3 px-card py-2.5 hover:bg-surface-sunken focus-visible:-outline-offset-2">
                  <Avatar name={f.display_name} src={f.avatar_url} />
                  <PersonName name={f.display_name} username={f.username} />
                </Link>
              </li>
            ))}
          </ul>
        </Card>
      )}
    </div>
  );
}

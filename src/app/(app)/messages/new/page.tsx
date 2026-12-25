import type { Metadata } from "next";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { getFriendsOverview } from "@/lib/data";
import { FriendPicker } from "./friend-picker";

export const metadata: Metadata = { title: "New message" };

/** Pick the friend to write to. Only friends: there are no messages from strangers here. */
export default async function NewMessagePage() {
  const { friends } = await getFriendsOverview();
  return (
    <div className="mx-auto w-full max-w-2xl">
      <PageHeader back={{ href: "/messages", label: "Messages" }} title="New message" />
      {friends.length === 0 ? (
        <EmptyState title="No friends to write to yet" action={<ButtonLink href="/friends/people" size="sm">Find friends</ButtonLink>}>
          You can message people once you&apos;re friends.
        </EmptyState>
      ) : (
        <FriendPicker friends={friends.map(({ id, username, display_name, avatar_url }) => ({ id, username, display_name, avatar_url: avatar_url ?? null }))} />
      )}
    </div>
  );
}

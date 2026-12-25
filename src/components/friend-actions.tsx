import Link from "next/link";
import { respondFriendAction, sendFriendRequestAction } from "@/app/(app)/friends/actions";
import { ActionIcon, ProfileActionRow, profileActionClasses } from "./profile-actions";
import { ReadingMatchShare } from "./reading-match-share";
import { PendingButton } from "./ui/pending-button";

type Friendship = { id: string; status: "pending" | "accepted"; incoming: boolean } | null;

/** Whether someone's page has any of these buttons: with no friendship and requests off it has none. */
export function hasFriendActions(friendship: Friendship, acceptsFriendRequests: boolean) {
  return friendship != null || acceptsFriendRequests;
}

/**
 * The buttons on someone else's page, in the same row your own page has: add them or answer
 * their request, and once you're friends message them, challenge them to a duel and see how your
 * ratings match. Unfriend, Block and Report are in the page's three-dot menu.
 */
export function FriendActions({
  person,
  firstName,
  friendship,
  acceptsFriendRequests,
  canSeeShelf,
}: {
  person: { id: string; username: string };
  firstName: string;
  friendship: Friendship;
  acceptsFriendRequests: boolean;
  canSeeShelf: boolean;
}) {
  if (!hasFriendActions(friendship, acceptsFriendRequests)) return null;
  if (!friendship) {
    return (
      <ProfileActionRow>
        <form action={sendFriendRequestAction}>
          <input type="hidden" name="userId" value={person.id} />
          <input type="hidden" name="username" value={person.username} />
          <PendingButton type="submit" className={profileActionClasses({ lead: true })}>
            <ActionIcon>
              <circle cx="10" cy="8" r="3.6" />
              <path d="M3.4 19.4c.5-3.6 3.1-5.6 6.6-5.6s6.1 2 6.6 5.6M19 7.4v5.2M16.4 10h5.2" />
            </ActionIcon>
            Add friend
          </PendingButton>
        </form>
      </ProfileActionRow>
    );
  }
  if (friendship.status === "pending") {
    return (
      <ProfileActionRow>
        {friendship.incoming && (
          <form action={respondFriendAction}>
            <input type="hidden" name="friendshipId" value={friendship.id} />
            <input type="hidden" name="op" value="accept" />
            <input type="hidden" name="username" value={person.username} />
            <PendingButton type="submit" className={profileActionClasses({ lead: true })}>
              <ActionIcon>
                <path d="m5 12.6 4.6 4.6L19.2 7.4" />
              </ActionIcon>
              Accept request
            </PendingButton>
          </form>
        )}
        <form action={respondFriendAction}>
          <input type="hidden" name="friendshipId" value={friendship.id} />
          <input type="hidden" name="op" value="remove" />
          <input type="hidden" name="username" value={person.username} />
          <PendingButton type="submit" className={profileActionClasses()}>
            <ActionIcon>
              <path d="m6.5 6.5 11 11M17.5 6.5l-11 11" />
            </ActionIcon>
            {friendship.incoming ? "Decline" : "Cancel request"}
          </PendingButton>
        </form>
      </ProfileActionRow>
    );
  }
  // Three of them (with the reading match) are too narrow for an icon beside each word.
  const look = profileActionClasses({ iconAbove: canSeeShelf });
  return (
    <ProfileActionRow>
      <Link href={`/messages/with/${person.username}`} prefetch={false} className={look}>
        <ActionIcon>
          <path d="M12 4.2c-4.8 0-8.6 3.2-8.6 7.2 0 2.3 1.2 4.3 3.2 5.6-.1 1.1-.6 2.1-1.5 3 1.7-.1 3.2-.7 4.4-1.7.8.2 1.6.3 2.5.3 4.8 0 8.6-3.2 8.6-7.2S16.8 4.2 12 4.2Z" />
        </ActionIcon>
        Message
      </Link>
      <Link href={`/friends/league?challenge=${person.id}#challenge`} aria-label={`Duel ${firstName}`} className={look}>
        <ActionIcon>
          <path d="M5 21V4M5 4.8c4.6-2 8.4 2 14 0v9.6c-5.6 2-9.4-2-14 0M12 5.3v9.6M5 9.6c4.6-2 8.4 2 14 0" />
        </ActionIcon>
        Duel
      </Link>
      {canSeeShelf && (
        <ReadingMatchShare friendId={person.id} className={look}>
          <ActionIcon>
            <path d="m12 3.6 2.6 5.3 5.8.8-4.2 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8-4.2-4.1 5.8-.8Z" />
            <path d="M12 3.6v13.3l-5.2 2.7 1-5.8-4.2-4.1 5.8-.8Z" fill="currentColor" />
          </ActionIcon>
        </ReadingMatchShare>
      )}
    </ProfileActionRow>
  );
}

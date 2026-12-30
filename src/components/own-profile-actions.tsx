import Link from "next/link";
import { LibraryCardShare } from "./library-card";
import { ActionIcon, ProfileActionRow, profileActionClasses } from "./profile-actions";

/** Your own page's two: make it yours, and its library card (which also shares the page's link). */
export function ProfileActions({
  username,
  displayName,
  timeZone,
  publicPage,
  shelfVisibility,
}: {
  username: string;
  displayName: string;
  timeZone: string;
  /** For the library card's "Let anyone open my page". */
  publicPage: boolean | null;
  shelfVisibility: string;
}) {
  return (
    <ProfileActionRow>
      <Link href="/profile/customize" aria-label="Customize your page" className={profileActionClasses()}>
        <ActionIcon>
          <path d="M9.8 12 18.4 3.7a1.35 1.35 0 0 1 1.9 1.9L12 14.2" />
          <path d="M9.8 12c-2.7-.3-4.4 1.2-4.6 3.5-.1 1.7-.8 2.8-2.2 3.6 3.7 1.5 8.8.8 9-4.9z" />
        </ActionIcon>
        Customize
      </Link>
      <LibraryCardShare
        username={username}
        displayName={displayName}
        timeZone={timeZone}
        publicPage={publicPage}
        shelfVisibility={shelfVisibility}
        className={profileActionClasses()}
      >
        <ActionIcon>
          <rect x="3" y="5" width="18" height="14" rx="2.5" />
          <circle cx="8.6" cy="10.4" r="1.7" />
          <path d="M5.9 15.4a2.8 2.8 0 0 1 5.4 0M14.4 9.6h3.4M14.4 12.4h3.4M14.4 15.2h3.4" />
        </ActionIcon>
        Library card
      </LibraryCardShare>
    </ProfileActionRow>
  );
}

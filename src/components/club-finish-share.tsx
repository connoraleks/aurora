import { SharePictureButton } from "@/components/share-picture";
import { CLUB_FINISH } from "@/domain/club-finish";
import { shareCardFileName } from "@/domain/share-card-files";

/** The button for a finished club book's picture: everyone's rating as a dot on one line, nobody named. */
export function ClubFinishShare({ clubBookId, clubName, bookId, title }: { clubBookId: string; clubName: string; bookId: string; title?: string }) {
  return (
    <SharePictureButton
      label={title ? `Share how we rated ${title}` : CLUB_FINISH.label}
      variant="secondary"
      request={{
        endpoint: "/api/v1/share-card",
        payload: { kind: "club_finish", clubBookId },
        linkPath: `/books/${bookId}`,
        fileName: shareCardFileName("club_finish", clubName),
        alt: CLUB_FINISH.alt,
      }}
      note={CLUB_FINISH.note}
    />
  );
}

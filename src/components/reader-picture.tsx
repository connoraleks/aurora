import { BookplateMark } from "@/components/bookplate";
import { Avatar } from "@/components/ui/avatar";
import type { Bookplate } from "@/domain/bookplate";
import { bookplateIsPicture } from "@/domain/profile-picture";

/** How large a bookplate is drawn where it takes the picture's place. */
const PLATE_SIZE = { md: 36, lg: 56 } as const;

/**
 * A reader's one picture on their page and their guestbook notes: their picture, or their
 * bookplate while they have none (or chose it as their picture). Never both side by side:
 * the bookplate is a stamp for notes and shared pictures, not a second picture.
 */
export function ReaderPicture({ name, src, plate, size = "md" }: { name: string; src: string | null; plate?: Bookplate | null; size?: keyof typeof PLATE_SIZE }) {
  if (plate && bookplateIsPicture(src)) return <BookplateMark plate={plate} size={PLATE_SIZE[size]} owner={name} />;
  return <Avatar name={name} src={src} size={size} />;
}

import { PICTURE_PAINTS, pictureLayers, readyPictureLabel, type ReadyPicture } from "@/domain/profile-picture";
import { cn } from "@/lib/cn";

/**
 * A ready-made profile picture drawn live, for picking one. Everywhere else it is the person's
 * saved image in an Avatar, like any photo (src/lib/profile-picture.tsx makes that image). The
 * hairline gives a drawing with pale pages at its foot an edge on Paper.
 */
export function ProfilePictureMark({ pick, decorative = false, className }: { pick: ReadyPicture; decorative?: boolean; className?: string }) {
  return (
    <svg
      viewBox="0 0 100 100"
      role={decorative ? undefined : "img"}
      aria-label={decorative ? undefined : readyPictureLabel(pick)}
      aria-hidden={decorative ? true : undefined}
      className={cn("block shrink-0 rounded-full ring-1 ring-line", className)}
    >
      <rect width={100} height={100} fill={PICTURE_PAINTS[pick.color].back} />
      {pictureLayers(pick).map((layer, i) => (
        <path key={i} {...layer} strokeLinecap="round" strokeLinejoin="round" />
      ))}
    </svg>
  );
}

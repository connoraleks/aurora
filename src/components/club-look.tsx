import { BookplateMark } from "@/components/bookplate";
import { BOOKPLATE_PAPER, INK_COLORS } from "@/domain/bookplate";
import { clubInk, emblemLabel, type ClubLook } from "@/domain/club-look";
import { cn } from "@/lib/cn";

/** A club's emblem. Decorative when the club's name sits right beside it. */
export function ClubEmblem({ look, clubName, size = 56, decorative = false, className }: { look: ClubLook; clubName?: string; size?: number; decorative?: boolean; className?: string }) {
  if (!look.emblem) return null;
  return <BookplateMark plate={look.emblem} size={size} decorative={decorative} label={emblemLabel(look.emblem, clubName)} className={className} />;
}

/**
 * A club's motto, printed like a label: the plate's paper with the club's ink on it, so the
 * color reads the same on Night and Paper.
 */
export function ClubMotto({ look, className }: { look: ClubLook; className?: string }) {
  if (!look.motto) return null;
  return (
    <p
      className={cn("w-fit max-w-full rounded-full px-3.5 py-1 font-display text-[15px] leading-snug font-medium italic", className)}
      style={{ backgroundColor: BOOKPLATE_PAPER, color: INK_COLORS[clubInk(look)] }}
    >
      {look.motto}
    </p>
  );
}

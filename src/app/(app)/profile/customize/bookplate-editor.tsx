"use client";

import { BookplateMark } from "@/components/bookplate";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import {
  BOOKPLATE_FRAMES,
  BOOKPLATE_INKS,
  BOOKPLATE_MOTIFS,
  BOOKPLATE_PAPER,
  DEFAULT_BOOKPLATE,
  FRAME_LABELS,
  INITIALS_MAX,
  INK_COLORS,
  INK_LABELS,
  MOTIF_LABELS,
  bookplateProblem,
  cleanInitials,
  initialsFromName,
  type Bookplate,
} from "@/domain/bookplate";
import { cn } from "@/lib/cn";
import { Section } from "./editor-parts";

const HINT = "A little emblem of your own. It signs your guestbook notes and stamps the pictures you share, like your library card. To use it as your picture too, choose Change picture in Settings.";

/** One choice of a bookplate's, or of a club's color: outlined, darker when picked. */
export function Pick({ selected, label, onClick, children }: { selected: boolean; label: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      aria-label={label}
      title={label}
      onClick={onClick}
      className={cn(
        "flex min-h-11 min-w-11 items-center justify-center rounded-xl border p-1.5 transition-colors",
        selected ? "border-ink bg-surface" : "border-line hover:border-line-strong",
      )}
    >
      {children}
    </button>
  );
}

/** A dab of ink on the plate's paper, so the dark inks show on a dark page. */
export function InkDab({ color }: { color: string }) {
  return <span aria-hidden className="size-7 rounded-full border-[3px]" style={{ backgroundColor: color, borderColor: BOOKPLATE_PAPER }} />;
}

/** Make, change or remove your bookplate. `value` is null while you have none. */
export function BookplateSection({ value, name, onChange }: { value: Bookplate | null; name: string; onChange: (next: Bookplate | null) => void }) {
  return (
    <Section id="bookplate" title="Bookplate" value={value ? "On" : "None"} hint={HINT}>
      <BookplatePicker value={value} name={name} onChange={onChange} />
    </Section>
  );
}

/**
 * The bookplate's choices on their own: shape, ink, drawing and initials. Also makes a club's
 * emblem (club settings), with its own words on the two buttons.
 */
export function BookplatePicker({
  value,
  name,
  onChange,
  make = "Make a bookplate",
  remove = "Remove bookplate",
}: {
  value: Bookplate | null;
  /** The name the suggested initials come from: yours, or the club's. */
  name: string;
  onChange: (next: Bookplate | null) => void;
  make?: string;
  remove?: string;
}) {
  if (!value) {
    const sample: Bookplate = { ...DEFAULT_BOOKPLATE, initials: initialsFromName(name) };
    return (
      <>
        <div className="flex flex-wrap items-center gap-4">
          <div className="flex items-center gap-2" aria-hidden>
            <BookplateMark plate={sample} size={56} decorative />
            <BookplateMark plate={{ ...sample, frame: "seal", ink: "forest", motif: "worm" }} size={56} decorative />
            <BookplateMark plate={{ ...sample, frame: "plate", ink: "navy", motif: "moon" }} size={56} decorative />
          </div>
          <Button type="button" variant="secondary" onClick={() => onChange(sample)}>
            {make}
          </Button>
        </div>
      </>
    );
  }
  const set = (patch: Partial<Bookplate>) => onChange({ ...value, ...patch });
  const problem = bookplateProblem(value);
  return (
    <>
      <div className="flex flex-wrap items-center gap-4">
        <BookplateMark plate={value} size={112} />
        <div className="flex flex-col gap-2">
          <div className="flex items-center gap-2">
            <BookplateMark plate={value} size={56} decorative />
            <BookplateMark plate={value} size={36} decorative />
            <BookplateMark plate={value} size={24} decorative />
          </div>
          <p className="text-sm text-ink-muted">How it prints at each size. Small ones show the drawing alone.</p>
        </div>
      </div>
      {problem && <ErrorText>{problem}</ErrorText>}
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Shape</legend>
        <div className="flex flex-wrap gap-2">
          {BOOKPLATE_FRAMES.map((frame) => (
            <Pick key={frame} selected={value.frame === frame} label={FRAME_LABELS[frame]} onClick={() => set({ frame })}>
              <span className="flex flex-col items-center gap-1 px-1 text-xs text-ink-muted">
                <BookplateMark plate={{ ...value, frame }} size={44} decorative />
                {FRAME_LABELS[frame]}
              </span>
            </Pick>
          ))}
        </div>
      </fieldset>
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Ink</legend>
        <div className="grid w-fit grid-cols-4 gap-2 sm:grid-cols-8">
          {BOOKPLATE_INKS.map((ink) => (
            <Pick key={ink} selected={value.ink === ink} label={INK_LABELS[ink]} onClick={() => set({ ink })}>
              <InkDab color={INK_COLORS[ink]} />
            </Pick>
          ))}
        </div>
      </fieldset>
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Drawing</legend>
        <div className="grid grid-cols-6 gap-2 sm:grid-cols-10">
          {BOOKPLATE_MOTIFS.map((motif) => (
            <Pick key={motif} selected={value.motif === motif} label={MOTIF_LABELS[motif]} onClick={() => set({ motif })}>
              <BookplateMark plate={{ frame: "round", ink: value.ink, motif, initials: "" }} size={32} decorative />
            </Pick>
          ))}
          <Pick selected={value.motif === null} label="None, initials only" onClick={() => set({ motif: null })}>
            <span className="text-xs text-ink-muted">None</span>
          </Pick>
        </div>
      </fieldset>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <label className="flex flex-col gap-2 text-sm font-medium text-ink">
          Initials
          <Input
            value={value.initials}
            maxLength={INITIALS_MAX * 2}
            onChange={(e) => set({ initials: cleanInitials(e.target.value) })}
            placeholder={initialsFromName(name) || "AB"}
            autoCapitalize="characters"
            autoComplete="off"
            spellCheck={false}
            className="max-w-28 font-display tracking-widest"
          />
          <span className="text-sm font-normal text-ink-muted">Up to {INITIALS_MAX} letters or numbers. Leave it empty for the drawing alone.</span>
        </label>
        <Button type="button" variant="ghost" size="sm" onClick={() => onChange(null)}>
          {remove}
        </Button>
      </div>
    </>
  );
}

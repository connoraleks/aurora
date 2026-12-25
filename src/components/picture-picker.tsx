"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { saveAvatarAction, savePictureAction, type PictureResult } from "@/app/(app)/settings/actions";
import { BookplateMark } from "@/components/bookplate";
import { ProfilePictureMark } from "@/components/profile-picture";
import { Avatar } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { themeRoot } from "@/components/ui/theme-root";
import { useDialogFocus } from "@/components/ui/use-dialog-focus";
import { BOOKPLATE_PAPER, type Bookplate } from "@/domain/bookplate";
import {
  BOOKPLATE_PICTURE_SCALE,
  PICTURE_COLORS,
  PICTURE_COLOR_LABELS,
  PICTURE_FILE_SIZE,
  PICTURE_LABELS,
  PICTURE_PAINTS,
  PROFILE_PICTURES,
  pictureKind,
  starterPicture,
  type PictureColor,
  type ProfilePicture,
  type ReadyPicture,
} from "@/domain/profile-picture";
import { cn } from "@/lib/cn";
import { browserClient } from "@/lib/supabase/lazy-client";

/** Square-crops and shrinks a photo to 512px JPEG in the browser before upload. */
async function shrinkPhoto(file: File): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  const side = Math.min(bitmap.width, bitmap.height);
  const size = Math.min(PICTURE_FILE_SIZE, side);
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("no canvas");
  ctx.drawImage(bitmap, (bitmap.width - side) / 2, (bitmap.height - side) / 2, side, side, 0, 0, size, size);
  return new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("encode"))), "image/jpeg", 0.86));
}

async function uploadPhoto(userId: string, photo: Blob): Promise<PictureResult> {
  try {
    const supabase = await browserClient();
    const path = `${userId}/${Date.now()}.jpg`;
    const { error } = await supabase.storage.from("avatars").upload(path, photo, { contentType: "image/jpeg" });
    if (error) throw error;
    return await saveAvatarAction(supabase.storage.from("avatars").getPublicUrl(path).data.publicUrl);
  } catch {
    return { error: "Couldn't upload that photo. Try again." };
  }
}

/** What Save would make your picture; "as-is" until you choose something. */
type Choice = { kind: "as-is" } | { kind: "photo"; photo: Blob; preview: string } | { kind: "bookplate" } | { kind: "ready"; picture: ProfilePicture };

/**
 * The one place to choose your picture: a photo, a ready-made drawing in a color, or your
 * bookplate. Opened from Settings, Make it yours and signing up. Matches the iPhone app's
 * ProfilePictureSheet.
 */
export function PicturePicker({
  name,
  userId,
  url,
  starter,
  first,
  plate,
  onClose,
  onSaved,
}: {
  name: string;
  userId: string;
  /** Your picture now, or null for none. */
  url: string | null;
  /** The drawing a new member is about to start with (signing up): the picker opens on it. */
  starter?: ReadyPicture;
  /** The drawing somebody just tapped to get here (Make it yours): picked already, for them to save. */
  first?: ReadyPicture;
  /** Your bookplate, when you have one. */
  plate: Bookplate | null;
  onClose: () => void;
  onSaved: (url: string | null) => void;
}) {
  const now = pictureKind(url);
  const opened = now.kind === "ready" ? now : now.kind === "none" ? starter : undefined;
  const [choice, setChoice] = useState<Choice>(first ? { kind: "ready", picture: first.picture } : opened ? { kind: "ready", picture: opened.picture } : now.kind === "bookplate" && plate ? { kind: "bookplate" } : { kind: "as-is" });
  const [color, setColor] = useState<PictureColor>(first?.color ?? opened?.color ?? starterPicture(userId).color);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const input = useRef<HTMLInputElement>(null);
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, true);

  const preview = choice.kind === "photo" ? choice.preview : null;
  useEffect(() => () => void (preview && URL.revokeObjectURL(preview)), [preview]);

  const changed =
    choice.kind === "photo" ||
    (choice.kind === "bookplate" && now.kind !== "bookplate") ||
    (choice.kind === "ready" && !(opened && opened.picture === choice.picture && opened.color === color));

  async function readPhoto(file: File) {
    setError(null);
    try {
      const photo = await shrinkPhoto(file);
      setChoice({ kind: "photo", photo, preview: URL.createObjectURL(photo) });
    } catch {
      setError("Couldn't open that photo. Try a JPEG or PNG.");
    }
  }

  function save() {
    if (choice.kind === "as-is") return;
    setError(null);
    startTransition(async () => {
      const result =
        choice.kind === "photo"
          ? await uploadPhoto(userId, choice.photo)
          : await savePictureAction(choice.kind === "ready" ? { kind: "ready", picture: choice.picture, color } : { kind: "bookplate" });
      if (result.error !== undefined) setError(result.error);
      else onSaved(result.url);
    });
  }

  return createPortal(
    <div
      ref={dialog}
      role="dialog"
      aria-modal="true"
      aria-labelledby="picture-picker-title"
      className="fixed inset-0 z-50 grid animate-fade-in place-items-center bg-bg/70 p-4 backdrop-blur-sm"
      onClick={(e) => e.target === e.currentTarget && onClose()}
      onKeyDown={(e) => e.key === "Escape" && onClose()}
    >
      <div className="@container glass flex max-h-[calc(100dvh-2rem)] w-full max-w-[35rem] animate-rise-in flex-col rounded-3xl border border-line bg-surface-raised shadow-[var(--shadow-md)]">
        <div className="flex items-center justify-between gap-3 px-5 pt-3 sm:px-7 sm:pt-5">
          <h2 id="picture-picker-title" className="font-display text-xl font-semibold text-ink">
            Profile picture
          </h2>
          <button type="button" onClick={onClose} aria-label="Close" className="-mr-3 flex size-11 flex-none items-center justify-center rounded-full text-ink-muted hover:bg-surface-sunken hover:text-ink">
            <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <path d="M4 4l8 8M12 4l-8 8" />
            </svg>
          </button>
        </div>

        <div className="flex min-h-0 flex-col gap-3 overflow-y-auto px-5 py-2 sm:gap-4 sm:px-7 sm:py-3">
          <div className="flex flex-wrap items-center gap-4">
            {choice.kind === "ready" ? (
              <ProfilePictureMark pick={{ picture: choice.picture, color }} className="size-22 sm:size-26" />
            ) : choice.kind === "bookplate" && plate ? (
              <span className="flex size-22 sm:size-26 shrink-0 items-center justify-center rounded-full ring-1 ring-line" style={{ backgroundColor: BOOKPLATE_PAPER }}>
                <span style={{ width: `${100 * BOOKPLATE_PICTURE_SCALE[plate.frame]}%` }}>
                  <BookplateMark plate={plate} size={104} className="h-auto w-full" />
                </span>
              </span>
            ) : (
              <Avatar name={name} src={preview ?? url} className="size-22 sm:size-26 text-3xl" />
            )}
            <div className="flex flex-1 basis-44 flex-wrap gap-2">
              <Button variant="secondary" className="px-4 whitespace-nowrap" disabled={pending} onClick={() => input.current?.click()}>
                <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round">
                  <path d="M3 6.5h3l1.4-2h5.2l1.4 2h3v9H3z" />
                  <circle cx="10" cy="10.8" r="2.6" />
                </svg>
                Upload a photo
              </Button>
              {plate && (
                <Button variant="secondary" disabled={pending} aria-pressed={choice.kind === "bookplate"} onClick={() => setChoice({ kind: "bookplate" })} className={cn("px-4 whitespace-nowrap", choice.kind === "bookplate" && "border-ink")}>
                  <BookplateMark plate={plate} size={20} decorative />
                  Use my bookplate
                </Button>
              )}
            </div>
            <input
              ref={input}
              type="file"
              accept="image/jpeg,image/png,image/webp,image/heic"
              aria-label="Upload a photo"
              className="hidden"
              onChange={(e) => {
                const file = e.target.files?.[0];
                if (file) void readPhoto(file);
                e.target.value = "";
              }}
            />
          </div>

          <fieldset className="flex flex-col">
            <legend className="text-sm font-medium text-ink">Color</legend>
            {/* Each swatch is a 44px tap; the row starts where the words above it do. */}
            <div className="-ml-2 flex @lg:gap-x-3">
              {PICTURE_COLORS.map((c) => (
                <button key={c} type="button" aria-pressed={color === c} aria-label={PICTURE_COLOR_LABELS[c]} title={PICTURE_COLOR_LABELS[c]} disabled={pending} onClick={() => setColor(c)} className="group flex h-11 max-w-11 min-w-0 flex-1 items-center justify-center">
                  <span
                    aria-hidden
                    className={cn("size-7 rounded-full border border-line-strong", color === c ? "outline-2 outline-offset-2 outline-ink" : "group-hover:border-ink-muted")}
                    style={{ backgroundColor: PICTURE_PAINTS[c].back }}
                  />
                </button>
              ))}
            </div>
          </fieldset>

          <fieldset className="flex flex-col">
            <legend className="pb-2 text-sm font-medium text-ink">Pictures</legend>
            <div className="grid grid-cols-4 gap-3 pb-1.5 @lg:grid-cols-6 @lg:gap-4">
              {PROFILE_PICTURES.map((picture) => {
                const picked = choice.kind === "ready" && choice.picture === picture;
                return (
                  <button
                    key={picture}
                    type="button"
                    aria-pressed={picked}
                    aria-label={PICTURE_LABELS[picture]}
                    title={PICTURE_LABELS[picture]}
                    disabled={pending}
                    onClick={() => setChoice({ kind: "ready", picture })}
                    className={cn("rounded-full transition-[scale] active:scale-[0.97]", picked && "outline-2 outline-offset-3 outline-ink")}
                  >
                    <ProfilePictureMark pick={{ picture, color }} decorative className="w-full" />
                  </button>
                );
              })}
            </div>
          </fieldset>
        </div>

        <div className="flex flex-wrap items-center justify-end gap-3 px-5 pt-2 pb-4 sm:px-7 sm:pb-6">
          {error && (
            <p role="alert" className="mr-auto text-sm text-danger">
              {error}
            </p>
          )}
          <Button variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button disabled={!changed || pending} onClick={save}>
            {pending ? "Saving…" : "Save picture"}
          </Button>
        </div>
      </div>
    </div>,
    themeRoot(),
  );
}

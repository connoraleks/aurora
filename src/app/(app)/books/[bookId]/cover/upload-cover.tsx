"use client";

import { useRouter } from "next/navigation";
import { useRef, useState, useTransition } from "react";
import { useWayBack } from "@/components/back-trail";
import { Button } from "@/components/ui/button";
import { fitWithin, uploadedCoverPath } from "@/domain/uploaded-covers";
import { browserClient } from "@/lib/supabase/lazy-client";
import { saveUploadedCoverAction } from "../../cover-actions";

/** Shrinks a photo to at most 1800px on its longer side, as a JPEG, in the browser. */
async function shrinkCover(file: File): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  const size = fitWithin(bitmap.width, bitmap.height);
  const canvas = document.createElement("canvas");
  canvas.width = size.width;
  canvas.height = size.height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("no canvas");
  ctx.drawImage(bitmap, 0, 0, size.width, size.height);
  return new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("encode"))), "image/jpeg", 0.88));
}

/** "Upload your own": a photo of your copy, or art for an edition no catalog has. */
export function UploadCover({ bookId, userId, disabled }: { bookId: string; userId: string; disabled?: boolean }) {
  const router = useRouter();
  const back = useWayBack({ href: `/books/${bookId}`, label: "" }).href;
  const input = useRef<HTMLInputElement>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  function upload(file: File) {
    setError(null);
    startTransition(async () => {
      try {
        const photo = await shrinkCover(file);
        const supabase = await browserClient();
        const path = uploadedCoverPath(userId, bookId);
        const { error: uploadError } = await supabase.storage.from("covers").upload(path, photo, { contentType: "image/jpeg" });
        if (uploadError) throw uploadError;
        const failed = await saveUploadedCoverAction(bookId, supabase.storage.from("covers").getPublicUrl(path).data.publicUrl);
        if (failed) {
          setError(failed);
          return;
        }
        router.push(back);
      } catch {
        setError("Couldn't upload that picture. Try a JPEG or PNG.");
      }
    });
  }

  return (
    <div className="flex flex-col gap-1.5">
      <div>
        <Button type="button" size="sm" variant="secondary" disabled={disabled || pending} onClick={() => input.current?.click()}>
          {pending ? "Uploading…" : "Upload your own"}
        </Button>
      </div>
      <p className="text-xs text-ink-muted">A photo of your copy, or art for an edition that isn&apos;t listed. Friends see it too; clubs keep the standard cover.</p>
      {error && <p className="text-sm text-danger">{error}</p>}
      <input
        ref={input}
        type="file"
        accept="image/jpeg,image/png,image/webp,image/heic"
        className="hidden"
        onChange={(e) => {
          const file = e.target.files?.[0];
          if (file) upload(file);
          e.target.value = "";
        }}
      />
    </div>
  );
}

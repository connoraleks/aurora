/**
 * Cover art readers upload for their own copy: covers/<user id>/<book id>-<time>.jpg in
 * Supabase Storage. The database (app.is_uploaded_cover) checks the same shape.
 */

/** Longest side of an uploaded cover, in pixels: sharp on the biggest widget tile. */
export const UPLOAD_MAX_SIDE = 1800;

export const uploadedCoverPath = (userId: string, bookId: string, now = Date.now()) => `${userId}/${bookId}-${now}.jpg`;

/** The public URL prefix for one reader's uploads. */
export const uploadedCoverPrefix = (supabaseUrl: string, userId: string) =>
  `${supabaseUrl.replace(/\/+$/, "")}/storage/v1/object/public/covers/${userId}/`;

/** Whether `url` is one of this reader's uploads (any file name we'd make). */
export function isUploadedCover(url: string | null | undefined, supabaseUrl: string, userId: string): boolean {
  if (!url) return false;
  const prefix = uploadedCoverPrefix(supabaseUrl, userId);
  return url.startsWith(prefix) && /^[A-Za-z0-9_-]{1,80}\.(?:jpg|jpeg|png|webp)$/.test(url.slice(prefix.length));
}

/** Files in a reader's folder that none of their books use any more. */
export function staleUploads(files: string[], usedUrls: (string | null)[], prefix: string): string[] {
  const used = new Set(usedUrls.flatMap((u) => (u?.startsWith(prefix) ? [u.slice(prefix.length)] : [])));
  return files.filter((f) => !used.has(f));
}

/** Size to draw a w x h photo at so its longer side is at most `max` (never enlarged). */
export function fitWithin(width: number, height: number, max = UPLOAD_MAX_SIDE): { width: number; height: number } {
  const ratio = Math.min(1, max / Math.max(width, height));
  return { width: Math.round(width * ratio), height: Math.round(height * ratio) };
}

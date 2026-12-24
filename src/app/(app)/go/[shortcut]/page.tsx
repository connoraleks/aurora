import { notFound, redirect } from "next/navigation";
import { byRecentActivity } from "@/domain/bookcase";
import { isShortcut, shortcutTarget } from "@/domain/shortcuts";
import { getMyShelf } from "@/lib/data";

/**
 * Where the app icon's shortcuts point (src/app/manifest.ts): finds the book you're reading
 * now, the same one Home leads with, and sends you to its log form, its page or its timer.
 */
export default async function ShortcutPage({ params }: PageProps<"/go/[shortcut]">) {
  const { shortcut } = await params;
  if (!isShortcut(shortcut)) notFound();
  const shelf = shortcut === "search" ? [] : await getMyShelf();
  const current = byRecentActivity(shelf.filter((e) => e.status === "reading"))[0];
  redirect(shortcutTarget(shortcut, current?.book.id ?? null));
}

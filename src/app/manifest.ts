import type { MetadataRoute } from "next";
import { SHORTCUTS } from "@/domain/shortcuts";

/**
 * Lets Chrome on Android (and desktop Chrome/Edge) install bookworms.live as an app on the
 * home screen, since there's no Android app. Icons are the iPhone app's own icon (Shelf),
 * drawn by scripts/app-icons.mjs; the maskable one keeps the shelf inside the middle 80% so
 * Android can crop it to any mask shape.
 * The proxy lets this through signed out (PUBLIC_PREFIXES).
 */
export default function manifest(): MetadataRoute.Manifest {
  return {
    id: "/home",
    name: "Book Worms",
    short_name: "Book Worms",
    description: "Your book club's home. Log progress in print, ebook or audiobook, chat without spoilers and plan your next meetup.",
    start_url: "/home",
    scope: "/",
    display: "standalone",
    // Night's background, so the splash screen matches the first page.
    background_color: "#0e0c0b",
    theme_color: "#0e0c0b",
    categories: ["books", "social"],
    icons: [
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      { src: "/icons/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
    // Hold the icon: the same four as the iPhone app's icon. /go/<id> finds your current book.
    shortcuts: SHORTCUTS.map((s) => ({
      name: s.name,
      url: `/go/${s.id}`,
      icons: [{ src: "/icons/icon-192.png", sizes: "192x192", type: "image/png" }],
    })),
  };
}

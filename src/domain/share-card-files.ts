/**
 * What a share picture's file is called. Apart from the pictures' words (share-card.ts), because
 * every Share button needs only this, and a page loads all of what its buttons import.
 */

import type { ShareCardKind } from "./share-card";

function slug(text: string): string {
  return text
    .normalize("NFKD")
    .replace(/[^\w\s-]/g, "")
    .trim()
    .toLowerCase()
    .replace(/[\s_-]+/g, "-")
    .slice(0, 40)
    .replace(/^-+|-+$/g, "");
}

/** "frankenstein-finished.png", "reading-streak.png", "the-night-owls-pick.png", "the-night-owls-ratings.png", "the-night-owls-next-book.png", "the-night-owls-club-card.png", "2026-in-books.png", "november-2026-in-books.png", "reader-portrait.png", "library-card.png", "checkout-card.png", "bookmark.png", "book-stack.png", "top-shelf.png", "help-me-pick.png" */
export function shareCardFileName(kind: ShareCardKind, name: string | number = ""): string {
  switch (kind) {
    case "finished":
      return `${slug(String(name)) || "book"}-finished.png`;
    case "streak":
      return "reading-streak.png";
    case "club_pick":
      return `${slug(String(name)) || "club"}-pick.png`;
    case "club_finish":
      return `${slug(String(name)) || "club"}-ratings.png`;
    case "club_showing":
      return `${slug(String(name)) || "club"}-next-book.png`;
    case "club_card":
      return `${slug(String(name)) || "club"}-club-card.png`;
    case "year":
      return `${name || "year"}-in-books.png`;
    case "month":
      // The month's title: "November 2026".
      return `${slug(String(name)) || "month"}-in-books.png`;
    case "portrait":
      return "reader-portrait.png";
    case "library_card":
      return "library-card.png";
    case "checkout_card":
      return "checkout-card.png";
    case "bookmark":
      return "bookmark.png";
    case "stack":
      return "book-stack.png";
    case "top_shelf":
      return "top-shelf.png";
    case "year_color":
      return `${name || "year"}-in-color.png`;
    case "reading_match":
      return "reading-match.png";
    case "pick_vote":
      return "help-me-pick.png";
  }
}

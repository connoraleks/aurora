"use client";

import { useState, type ReactNode } from "react";
import { Input } from "@/components/ui/field";
import { matchFriends } from "@/domain/friend-status";

/**
 * A screen that asks for a friend (who to write to, send a shelf to, recommend a book to): the box
 * to search in, the friends it leaves, and what stands in their place when none match. What a row
 * does is the screen's own; its words are `PersonName`.
 */
export function usePickFriend<P extends { username: string; display_name: string }>(friends: P[]): { box: ReactNode; shown: P[]; none: ReactNode } {
  const [query, setQuery] = useState("");
  // One letter leaves too many to be worth hiding the rest for.
  const shown = query.trim().length >= 2 ? matchFriends(friends, query) : friends;
  return {
    box: (
      <Input
        type="search"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        placeholder="Search your friends"
        aria-label="Search your friends"
        autoComplete="off"
        className="shrink-0"
      />
    ),
    shown,
    none: shown.length === 0 && <p className="text-sm text-ink-muted">None of your friends match that.</p>,
  };
}

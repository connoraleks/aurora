/**
 * Arranging club discussion for display. Comments arrive ordered by anchor then time;
 * replies nest under their parent. A reply whose parent the viewer can't see (blocked
 * author, hidden by an admin) is shown at the top level instead of disappearing.
 */

export interface ThreadComment {
  id: string;
  parent_id: string | null;
  anchor_percent: number;
  created_at: string;
  deleted_at: string | null;
}

export interface Thread<T extends ThreadComment> {
  comment: T;
  replies: T[];
  /** True when this is a reply whose parent isn't visible to the viewer. */
  orphan: boolean;
}

export function buildThreads<T extends ThreadComment>(comments: T[]): Thread<T>[] {
  const byId = new Map(comments.map((c) => [c.id, c]));
  const rootOf = (c: T): T => {
    let current = c;
    const seen = new Set<string>();
    while (current.parent_id && byId.has(current.parent_id) && !seen.has(current.id)) {
      seen.add(current.id);
      current = byId.get(current.parent_id)!;
    }
    return current;
  };

  const threads = new Map<string, Thread<T>>();
  for (const c of comments) {
    const root = rootOf(c);
    if (!threads.has(root.id)) {
      threads.set(root.id, { comment: root, replies: [], orphan: root.parent_id != null });
    }
    if (root.id !== c.id) threads.get(root.id)!.replies.push(c);
  }

  const result = [...threads.values()]
    // A deleted comment only stays as a placeholder while it has replies.
    .filter((t) => !t.comment.deleted_at || t.replies.some((r) => !r.deleted_at));
  for (const t of result) {
    t.replies = t.replies.filter((r) => !r.deleted_at).sort((a, b) => a.created_at.localeCompare(b.created_at));
  }
  return result.sort(
    (a, b) => a.comment.anchor_percent - b.comment.anchor_percent || a.comment.created_at.localeCompare(b.comment.created_at),
  );
}

/** "Up to 34%" or "Ch. 12 · 34%" for a comment's spoiler level. */
export function anchorText(percent: number, label: string | null): string {
  const pct = percent <= 0 ? "Start" : percent >= 100 ? "The end" : `${Math.floor(percent)}%`;
  return label ? `${label} · ${pct}` : pct;
}

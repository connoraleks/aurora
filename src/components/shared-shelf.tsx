"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { quickShelveAction } from "@/app/(app)/books/menu-actions";
import { putBackOnShelfAction, reorderShelfBooksAction, takeOffShelfAction } from "@/app/(app)/shelf/actions";
import {
  addShelfToListAction,
  decideSuggestionAction,
  deleteShelfReplyAction,
  loadShelfRepliesAction,
  postShelfReplyAction,
  saveShelfCopyAction,
  sendShelfToFriendAction,
  setShelfNoteAction,
  setShelfSharingAction,
  shareShelfAction,
  suggestShelfBookAction,
  withdrawSuggestionAction,
} from "@/app/(app)/shelves/actions";
import { ReplyList, type ThreadReply } from "@/components/reply-thread";
import { ReportForm } from "@/components/report-button";
import { RenameShelfForm } from "@/components/shelf-forms";
import { ShelfBookRow, ShelfMark } from "@/components/shelf-book-row";
import { ShelfDialog } from "@/components/shelf-menu";
import { AskFirst } from "@/components/ui/ask-first";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose } from "@/components/ui/dialog";
import { ErrorText } from "@/components/ui/error-text";
import { Input, Textarea } from "@/components/ui/field";
import { menuItem } from "@/components/ui/menu";
import { Check, PickOne, SwitchKnob } from "@/components/ui/menu-icons";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import { showNote } from "@/components/ui/note";
import { Popover } from "@/components/ui/popover";
import { QuietButton } from "@/components/ui/quiet-button";
import { SectionCard } from "@/components/ui/section-card";
import { themeRoot } from "@/components/ui/theme-root";
import { useCatalogSearch } from "@/components/use-catalog-search";
import type { BookCandidate } from "@/domain/book-search";
import { matchFriends } from "@/domain/friend-status";
import { displayText } from "@/domain/moderation";
import { MIN_QUERY } from "@/domain/search";
import {
  SHELF_NOTE_MAX,
  SHELF_REPLY_MAX,
  SHELF_VISIBILITIES,
  SHELF_VISIBILITY_LABEL,
  addMissingLabel,
  addedMissingText,
  libraryAudience,
  sharedStatusText,
  shelfPath,
  type SharedShelf,
  type ShelfBook,
  type ShelfPerson,
  type ShelfSuggestion,
  type ShelfVisibility,
} from "@/domain/shelves";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

/**
 * The parts of a shelf's own page that do something (src/app/(app)/shelves/[id]): what a
 * friend can do with it, the replies under it, the books with your marks, and for its owner
 * the Sharing card, friends' suggestions and the books with their notes and order. The iPhone
 * app's is ios/Aurora/Shelf/SharedShelfView.swift.
 */

const day = new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric" });

// ---------------------------------------------------------------------------
// Somebody else's shelf
// ---------------------------------------------------------------------------

/** "Add 4 to Want to read", "Save a copy", "Suggest a book", and the suggestions of yours still waiting. */
export function ShelfActions({ shelf }: { shelf: SharedShelf }) {
  const router = useRouter();
  const [busy, start] = useTransition();
  const [said, setSaid] = useState<string | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [suggesting, setSuggesting] = useState(false);
  const owner = firstName(shelf.owner.display_name);
  const add = addMissingLabel(shelf.missing);

  function run(work: () => Promise<{ error?: string; said?: string; go?: string }>) {
    setProblem(null);
    start(async () => {
      const result = await work().catch(() => ({ error: "That didn't work. Try again." }) as { error?: string; said?: string; go?: string });
      if (result.error) return setProblem(result.error);
      if (result.go) return router.push(result.go);
      setSaid(result.said ?? null);
      router.refresh();
    });
  }

  return (
    <div className="flex flex-col gap-2.5">
      <div className="flex flex-wrap gap-2">
        {add && (
          <Button
            size="sm"
            disabled={busy}
            onClick={() =>
              run(async () => {
                const r = await addShelfToListAction(shelf.id);
                return r.error ? r : { said: addedMissingText(r.added ?? 0) };
              })
            }
          >
            {add}
          </Button>
        )}
        <Button
          size="sm"
          variant="secondary"
          disabled={busy}
          onClick={() =>
            run(async () => {
              const r = await saveShelfCopyAction(shelf.id);
              if (r.error || !r.copyId) return { error: r.error ?? "Couldn't save a copy. Try again." };
              showNote({ text: "Saved to your shelves. This copy is yours to change." });
              return { go: shelfPath(r.copyId) };
            })
          }
        >
          Save a copy
        </Button>
        {shelf.can_answer && (
          <Button size="sm" variant="secondary" aria-haspopup="dialog" onClick={() => setSuggesting(true)}>
            Suggest a book
          </Button>
        )}
      </div>
      <p role="status" className="text-sm text-ink-muted empty:hidden">
        {busy ? "Working…" : said}
      </p>
      {problem && <ErrorText>{problem}</ErrorText>}
      {shelf.suggestions.length > 0 && (
        <ul className="flex flex-col gap-1.5">
          {shelf.suggestions.map((s) => (
            <li key={s.id} className="flex flex-wrap items-baseline gap-x-2 text-sm text-ink-muted">
              <span>
                You suggested <span className="font-medium text-ink">{s.book.title}</span>. {owner} hasn&apos;t answered yet.
              </span>
              <QuietButton
                disabled={busy}
                onClick={() =>
                  run(async () => {
                    const r = await withdrawSuggestionAction(s.id, shelf.id);
                    return r.error ? r : { said: "Taken back." };
                  })
                }
              >
                Take back
              </QuietButton>
            </li>
          ))}
        </ul>
      )}
      {/* On the page's own layer: inside this frosted card "fixed" would mean the card, not the window. */}
      {suggesting &&
        createPortal(
          <SuggestBookDialog
            shelf={shelf}
            onClose={(sent) => {
              setSuggesting(false);
              if (sent) {
                setSaid(`Sent. ${owner} decides whether it goes on.`);
                router.refresh();
              }
            }}
          />,
          themeRoot(),
        )}
    </div>
  );
}

const keyOf = (b: BookCandidate) => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;
const RESULTS_SHOWN = 8;

/** "Suggest a book": find one, say why it belongs if you like, and send it to the shelf's owner. */
function SuggestBookDialog({ shelf, onClose }: { shelf: SharedShelf; onClose: (sent: boolean) => void }) {
  const [query, setQuery] = useState("");
  const [book, setBook] = useState<BookCandidate | null>(null);
  const [note, setNote] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [sending, start] = useTransition();
  const owner = firstName(shelf.owner.display_name);
  const q = query.trim();
  const typed = q.length >= MIN_QUERY;
  const search = useCatalogSearch("books", q, { waitMs: 150, instant: true });
  const found = (search.found?.results ?? []).slice(0, RESULTS_SHOWN);

  function send() {
    if (!book || sending) return;
    setProblem(null);
    start(async () => {
      const fd = new FormData();
      fd.set("shelfId", shelf.id);
      fd.set("ownerName", shelf.owner.display_name);
      fd.set("candidate", JSON.stringify(book));
      fd.set("note", note);
      const { error } = await suggestShelfBookAction(fd).catch(() => ({ error: "Couldn't send your suggestion. Try again." }));
      if (error) setProblem(error);
      else onClose(true);
    });
  }

  return (
    <Dialog titleId="suggest-book-title" onClose={() => onClose(false)} className="max-w-lg gap-4 pt-5 sm:px-6 sm:pt-6 sm:pb-6">
      <div className="flex items-start justify-between gap-3">
        <h2 id="suggest-book-title" className="min-w-0 self-center font-display text-xl font-semibold text-ink">
          Suggest a book
        </h2>
        <DialogClose onClick={() => onClose(false)} />
      </div>
      <p className="text-sm text-ink-muted">
        For {owner}&apos;s shelf, <span className="font-medium text-ink">{shelf.name}</span>. {owner} decides whether it goes on.
      </p>
      {book ? (
        <>
          <div className="flex items-center gap-3 rounded-xl border border-line bg-surface-sunken p-3">
            <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-10 shrink-0" />
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="line-clamp-2 font-medium text-ink">{book.title}</span>
              <span className="truncate text-sm text-ink-muted">{book.authors.join(", ")}</span>
            </span>
            <QuietButton className="self-center" onClick={() => setBook(null)}>
              Change
            </QuietButton>
          </div>
          <label className="flex flex-col gap-1 text-sm font-medium text-ink">
            <span>
              Why it belongs <span className="font-normal text-ink-faint">(optional)</span>
            </span>
            <Textarea value={note} onChange={(e) => setNote(e.target.value)} maxLength={SHELF_NOTE_MAX} rows={2} className="min-h-16" data-autofocus />
          </label>
          {problem && <ErrorText>{problem}</ErrorText>}
          <div className="flex justify-end">
            <Button onClick={send} disabled={sending}>
              {sending ? "Sending…" : `Send to ${owner}`}
            </Button>
          </div>
        </>
      ) : (
        <>
          <Input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Title, author or ISBN"
            aria-label="Search for a book to suggest"
            autoFocus
            autoComplete="off"
            enterKeyHint="search"
            className="shrink-0"
          />
          <div className="-mx-1 flex h-[50dvh] min-h-0 flex-col overflow-y-auto overscroll-contain px-1 sm:h-[22rem]">
            <ul className="flex flex-col divide-y divide-line">
              {found.map((b) => (
                <li key={keyOf(b)} className="flex items-center gap-3 py-2.5">
                  <BookCover title={b.title} authors={b.authors} src={b.coverUrl} className="w-10 shrink-0" />
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="line-clamp-2 font-medium text-ink">{b.title}</span>
                    <span className="truncate text-sm text-ink-muted">{[b.authors.join(", "), b.publishedYear].filter(Boolean).join(" · ")}</span>
                  </span>
                  <Button size="sm" variant="secondary" onClick={() => setBook(b)} aria-label={`Pick ${b.title}`}>
                    Pick
                  </Button>
                </li>
              ))}
            </ul>
            <p role="status" className="py-2 text-sm text-ink-muted empty:hidden">
              {!typed
                ? "Search for the book you have in mind."
                : search.status === "error"
                  ? "Book search isn't responding. Try again in a moment."
                  : search.status === "done" && found.length === 0
                    ? "No books match. Try fewer words."
                    : search.status !== "done" && found.length === 0
                      ? "Searching…"
                      : ""}
            </p>
          </div>
        </>
      )}
    </Dialog>
  );
}

/** The thread under a shelf, always open on its page. Friends and clubmates write; anyone who can see the shelf reads. */
export function ShelfReplies({ shelf, viewerId, filterProfanity }: { shelf: SharedShelf; viewerId: string; filterProfanity: boolean }) {
  const [replies, setReplies] = useState<ThreadReply[]>(shelf.replies);
  // The page reloaded with other replies (somebody else answered): the server's list wins.
  const [seen, setSeen] = useState(shelf.replies);
  if (seen !== shelf.replies) {
    setSeen(shelf.replies);
    setReplies(shelf.replies);
  }
  const mine = shelf.viewer === "owner";
  return (
    <SectionCard id="replies" title="Replies" aside={replies.length > 0 ? <span className="text-sm text-ink-faint tabular-nums">{replies.length}</span> : null}>
      <ReplyList
        owner={shelf.owner}
        ownerBadge="Shelf owner"
        reportType="shelf_reply"
        max={SHELF_REPLY_MAX}
        viewerId={viewerId}
        filterProfanity={filterProfanity}
        replies={replies}
        onChange={setReplies}
        canWrite={shelf.can_answer}
        empty={
          <p className="text-sm text-ink-muted">
            {mine
              ? "Nothing yet. Friends who open your shelf can answer here."
              : shelf.can_answer
                ? `Be the first to tell ${firstName(shelf.owner.display_name)} what you think.`
                : "Nothing yet."}
          </p>
        }
        actions={{
          load: () => loadShelfRepliesAction(shelf.id),
          post: (body) => postShelfReplyAction(shelf.id, body),
          remove: (replyId) => deleteShelfReplyAction(replyId, shelf.id),
        }}
      />
    </SectionCard>
  );
}

/** "Add" beside a book you don't have: it goes on your Want to read. */
export function AddShelfBook({ entry }: { entry: ShelfBook }) {
  const router = useRouter();
  const [adding, start] = useTransition();
  const [added, setAdded] = useState(false);
  if (entry.mine) return <ShelfMark mine={entry.mine} />;
  if (added) return <ShelfMark mine={{ status: "want_to_read", percent: 0 }} />;
  return (
    <Button
      size="sm"
      variant="secondary"
      disabled={adding}
      aria-label={`Add ${entry.book.title} to Want to read`}
      onClick={() =>
        start(async () => {
          const { ok } = await quickShelveAction(entry.book.id, "want_to_read").catch(() => ({ ok: false }));
          if (!ok) return showNote({ text: "Couldn't add it. Try again.", problem: true });
          setAdded(true);
          router.refresh();
        })
      }
    >
      <span aria-hidden>+</span> {adding ? "Adding…" : "Add"}
    </Button>
  );
}

/** "Report this shelf" in its ⋯ menu, for whoever isn't its owner. */
export function ShelfMoreMenu({ shelf }: { shelf: SharedShelf }) {
  const [reporting, setReporting] = useState(false);
  return (
    <>
      <MoreMenu label={`More for ${shelf.name}`}>
        <MoreMenuItem danger onSelect={() => setReporting(true)}>
          Report this shelf
        </MoreMenuItem>
      </MoreMenu>
      {reporting && (
        <div className="basis-full">
          <ReportForm subjectType="shelf" subjectId={shelf.id} onCancel={() => setReporting(false)} />
        </div>
      )}
    </>
  );
}

// ---------------------------------------------------------------------------
// Your own shelf
// ---------------------------------------------------------------------------

/** "Rename" beside "Your shelf · 12 books": the same dialog as the Library's shelf menu. */
export function RenameShelfLink({ shelf }: { shelf: Pick<SharedShelf, "id" | "name" | "description"> }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  return (
    <>
      <button type="button" className="font-semibold text-accent hover:underline" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        Rename
      </button>
      {open && (
        <ShelfDialog title="Rename shelf" onClose={() => setOpen(false)}>
          <RenameShelfForm
            shelfId={shelf.id}
            name={shelf.name}
            description={shelf.description}
            onSaved={() => {
              setOpen(false);
              router.refresh();
            }}
            onCancel={() => setOpen(false)}
          />
        </ShelfDialog>
      )}
    </>
  );
}

/**
 * The owner's Sharing card: who can see the shelf, whether its books are numbered, and the
 * three ways to send it. Nothing is posted until "Share with friends", and that posts once.
 */
export function ShelfSharing({ shelf, librarySetting, friends }: { shelf: SharedShelf; librarySetting: string; friends: ShelfPerson[] }) {
  const router = useRouter();
  const [visibility, setVisibility] = useState<ShelfVisibility>(shelf.visibility);
  const [numbered, setNumbered] = useState(shelf.numbered);
  const [saving, start] = useTransition();
  const [problem, setProblem] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);
  const [sending, setSending] = useState(false);
  const [copied, setCopied] = useState(false);

  // Nobody else can open it: its own setting, or a library kept to yourself.
  const closed = visibility === "private" || (visibility === "library" && librarySetting === "only_me");
  const pill = visibility === "library" ? libraryAudience(librarySetting) : SHELF_VISIBILITY_LABEL[visibility].label;
  const status = sharedStatusText(shelf, (iso) => day.format(new Date(iso)));

  function save(change: { visibility?: ShelfVisibility; numbered?: boolean }, undo: () => void) {
    setProblem(null);
    start(async () => {
      const { error } = await setShelfSharingAction(shelf.id, change).catch(() => ({ error: "Couldn't save that. Try again." }));
      if (error) {
        undo();
        setProblem(error);
      } else router.refresh();
    });
  }

  async function copyLink() {
    const url = new URL(shelfPath(shelf.id), window.location.origin).toString();
    if (navigator.share) {
      try {
        await navigator.share({ title: shelf.name, url });
        return;
      } catch (error) {
        // Closed without sharing: nothing to copy. Not allowed here: copy instead.
        if (error instanceof DOMException && error.name === "AbortError") return;
      }
    }
    await navigator.clipboard?.writeText(url);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }

  return (
    <SectionCard id="sharing" title="Sharing">
      <div className="flex items-center justify-between gap-4">
        <span className="flex min-w-0 flex-col">
          <span className="text-sm font-semibold text-ink">Who can see it</span>
          <span className="text-xs text-ink-faint">
            {visibility === "library" ? "Starts the same as your library." : visibility === "private" ? "Nobody else can open it." : "Opens without an account too. Never a private book."}
          </span>
        </span>
        <Popover
          key={visibility}
          menu
          // Over the page: the card under this one would paint over a panel kept inside it.
          floating
          ariaLabel={`Who can see it: ${pill}. Choose another`}
          panelClassName="w-[min(19rem,calc(100vw-2rem))]"
          buttonClassName="tap-target glass inline-flex h-9 max-w-full shrink-0 items-center gap-2 rounded-full border border-line-strong pr-3 pl-3.5 text-sm font-medium text-ink transition-colors hover:border-ink-faint"
          label={
            <>
              <span className="min-w-0 truncate">{pill}</span>
              <PickOne />
            </>
          }
        >
          {SHELF_VISIBILITIES.map((v) => (
            <button
              key={v}
              type="button"
              role="menuitemradio"
              aria-checked={v === visibility}
              data-menu-close
              className={menuItem}
              onClick={() => {
                if (v === visibility) return;
                const was = visibility;
                setVisibility(v);
                save({ visibility: v }, () => setVisibility(was));
              }}
            >
              <span className="flex min-w-0 flex-col text-left">
                <span>{v === "library" ? `Same as my library (${libraryAudience(librarySetting).toLowerCase()})` : SHELF_VISIBILITY_LABEL[v].label}</span>
                <span className="text-xs whitespace-normal text-ink-faint">{SHELF_VISIBILITY_LABEL[v].hint}</span>
              </span>
              {v === visibility && <Check />}
            </button>
          ))}
        </Popover>
      </div>
      <button
        type="button"
        role="switch"
        aria-checked={numbered}
        className="flex items-center justify-between gap-4 text-left"
        onClick={() => {
          const next = !numbered;
          setNumbered(next);
          save({ numbered: next }, () => setNumbered(!next));
        }}
      >
        <span className="flex min-w-0 flex-col">
          <span className="text-sm font-semibold text-ink">Number the books</span>
          <span className="text-xs text-ink-faint">1, 2, 3 in the order you put them.</span>
        </span>
        <SwitchKnob on={numbered} />
      </button>
      {closed ? (
        <p className="text-sm text-ink-muted">
          {visibility === "private"
            ? "Only you can open this shelf, so there is nothing to share yet."
            : "Your library is set to Only me, so this shelf is too. Pick “Anyone with the link” to share it anyway."}
        </p>
      ) : (
        <div className="flex flex-wrap gap-2">
          <Button size="sm" disabled={!!shelf.shared_at || asking} onClick={() => setAsking(true)}>
            {shelf.shared_at ? "Shared with friends" : "Share with friends"}
          </Button>
          <Button size="sm" variant="secondary" aria-haspopup="dialog" onClick={() => setSending(true)}>
            Send to one friend
          </Button>
          <Button size="sm" variant="secondary" onClick={copyLink}>
            <LinkIcon />
            <span aria-live="polite">{copied ? "Link copied" : "Copy link"}</span>
          </Button>
        </div>
      )}
      {asking && (
        <AskFirst
          question="Share this shelf with friends?"
          detail="It shows once in their Activity, with your notes. Books you keep private stay out of it."
          confirmLabel="Share"
          action={async () => {
            const result = await shareShelfAction(shelf.id);
            if (result.error) return result;
            setAsking(false);
            router.refresh();
          }}
          fields={{}}
          onCancel={() => setAsking(false)}
        />
      )}
      {/* The day is the reader's own, which the server doesn't know. */}
      {status && !closed && (
        <p className="text-xs text-ink-faint" suppressHydrationWarning>
          {status}
        </p>
      )}
      <p aria-live="polite" className={cn("text-sm", !saving && !problem && "sr-only", problem ? "text-danger" : "text-ink-faint")}>
        {saving ? "Saving…" : (problem ?? "")}
      </p>
      {sending && createPortal(<SendShelfDialog shelf={shelf} friends={friends} onClose={() => setSending(false)} />, themeRoot())}
    </SectionCard>
  );
}

function LinkIcon() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
      <path d="M8.5 11.5a3 3 0 0 0 4.2 0l2.6-2.6a3 3 0 0 0-4.2-4.2l-.9.9M11.5 8.5a3 3 0 0 0-4.2 0l-2.6 2.6a3 3 0 0 0 4.2 4.2l.9-.9" />
    </svg>
  );
}

/** "Send to one friend": pick a friend, and the shelf's link goes to your conversation with them. */
function SendShelfDialog({ shelf, friends, onClose }: { shelf: SharedShelf; friends: ShelfPerson[]; onClose: () => void }) {
  const [query, setQuery] = useState("");
  const [sent, setSent] = useState<ReadonlyMap<string, string>>(new Map());
  const [busy, setBusy] = useState<string | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const shown = query.trim().length >= 2 ? matchFriends(friends, query) : friends;

  async function send(friend: ShelfPerson) {
    setProblem(null);
    setBusy(friend.id);
    const result = await sendShelfToFriendAction(shelf.id, friend.id).catch(() => ({ error: "Couldn't send it. Try again." }) as { error?: string; conversationId?: string });
    setBusy(null);
    if (result.error || !result.conversationId) return setProblem(result.error ?? "Couldn't send it. Try again.");
    setSent((m) => new Map(m).set(friend.id, result.conversationId!));
  }

  return (
    <Dialog titleId="send-shelf-title" onClose={onClose} className="max-w-md gap-4 pt-5 sm:px-6 sm:pt-6 sm:pb-6">
      <div className="flex items-start justify-between gap-3">
        <h2 id="send-shelf-title" className="min-w-0 self-center font-display text-xl font-semibold text-ink">
          Send to a friend
        </h2>
        <DialogClose onClick={onClose} />
      </div>
      {friends.length === 0 ? (
        <p className="text-sm text-ink-muted">
          You have no friends here yet.{" "}
          <Link href="/friends/people" className="font-medium text-ink underline underline-offset-2">
            Find people
          </Link>
        </p>
      ) : (
        <>
          <Input type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search your friends" aria-label="Search your friends" autoComplete="off" className="shrink-0" />
          {problem && <ErrorText>{problem}</ErrorText>}
          <ul className="-mx-1 flex max-h-[50dvh] min-h-0 flex-col divide-y divide-line overflow-y-auto px-1 sm:max-h-[20rem]">
            {shown.map((f) => {
              const conversation = sent.get(f.id);
              return (
                <li key={f.id} className="flex items-center gap-3 py-2.5">
                  <Avatar name={f.display_name} src={f.avatar_url} />
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm font-medium text-ink">{f.display_name}</span>
                    <span className="truncate text-xs text-ink-faint">@{f.username}</span>
                  </span>
                  {conversation ? (
                    <Link href={`/messages/${conversation}`} className="text-sm font-medium text-accent hover:underline">
                      Sent. Open chat
                    </Link>
                  ) : (
                    <Button size="sm" variant="secondary" disabled={busy !== null} onClick={() => void send(f)} aria-label={`Send to ${f.display_name}`}>
                      {busy === f.id ? "Sending…" : "Send"}
                    </Button>
                  )}
                </li>
              );
            })}
          </ul>
          {shown.length === 0 && <p className="text-sm text-ink-muted">None of your friends match that.</p>}
        </>
      )}
    </Dialog>
  );
}

/** Books friends think belong on your shelf: "Add to shelf" or "Not this one". A no tells nobody. */
export function ShelfSuggestions({ shelf, filterProfanity }: { shelf: SharedShelf; filterProfanity: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);
  const [gone, setGone] = useState<ReadonlySet<string>>(new Set());
  const [problem, setProblem] = useState<string | null>(null);
  const waiting = shelf.suggestions.filter((s) => !gone.has(s.id));
  if (waiting.length === 0) return null;

  async function decide(s: ShelfSuggestion, add: boolean) {
    setProblem(null);
    setBusy(s.id);
    const { error } = await decideSuggestionAction(s.id, shelf.id, add).catch(() => ({ error: "Couldn't save that. Try again." }));
    setBusy(null);
    if (error) return setProblem(error);
    setGone((g) => new Set(g).add(s.id));
    if (add) showNote({ text: `${s.book.title} is on the shelf.` });
    router.refresh();
  }

  return (
    <SectionCard id="suggestions" title="Suggested by friends" aside={<span className="text-sm text-ink-faint tabular-nums">{waiting.length}</span>}>
      <ul className="-my-3 flex flex-col divide-y divide-line">
        {waiting.map((s) => {
          const who = s.from ? firstName(s.from.display_name) : "A friend";
          return (
            <li key={s.id} className="flex items-start gap-3 py-3">
              <Link href={`/books/${s.book.id}`} className="shrink-0" tabIndex={-1} aria-hidden>
                <BookCover title={s.book.title} authors={s.book.authors} src={s.book.cover_url} className="w-10" />
              </Link>
              <span className="flex min-w-0 flex-1 flex-col gap-1.5">
                <span className="text-sm text-ink-muted">
                  {s.from ? (
                    <Link href={`/people/${s.from.username}`} className="font-semibold text-ink hover:text-accent">
                      {who}
                    </Link>
                  ) : (
                    <span className="font-semibold text-ink">{who}</span>
                  )}{" "}
                  thinks{" "}
                  <Link href={`/books/${s.book.id}`} className="font-semibold text-ink hover:text-accent">
                    {s.book.title}
                  </Link>{" "}
                  belongs here
                </span>
                {s.note && <span className="text-sm break-words text-ink-muted">“{displayText(s.note, filterProfanity)}”</span>}
                <span className="flex flex-wrap gap-2">
                  <Button size="sm" disabled={busy !== null} onClick={() => void decide(s, true)}>
                    {busy === s.id ? "Saving…" : "Add to shelf"}
                  </Button>
                  <Button size="sm" variant="ghost" disabled={busy !== null} onClick={() => void decide(s, false)}>
                    Not this one
                  </Button>
                </span>
              </span>
            </li>
          );
        })}
      </ul>
      {problem && <ErrorText>{problem}</ErrorText>}
    </SectionCard>
  );
}

const MIME = "application/x-aurora-shelf-book";

/**
 * Your shelf's books in your order, each with its note. Drag a row to move it, or open its
 * grip for Move up and Move down (a finger's way); the numbers follow the order.
 */
export function OwnShelfBooks({ shelf, filterProfanity, add }: { shelf: SharedShelf; filterProfanity: boolean; add?: ReactNode }) {
  const router = useRouter();
  const [books, setBooks] = useState(shelf.books);
  // The page reloaded with other books (one was added, a suggestion went on): the server's list wins.
  const [seen, setSeen] = useState(shelf.books);
  if (seen !== shelf.books) {
    setSeen(shelf.books);
    setBooks(shelf.books);
  }
  const [dragging, setDragging] = useState<string | null>(null);
  const [over, setOver] = useState<number | null>(null);
  const [editing, setEditing] = useState<string | null>(null);

  async function saveOrder(next: ShelfBook[], was: ShelfBook[]) {
    setBooks(next);
    const fd = new FormData();
    fd.set("shelfId", shelf.id);
    fd.set("entryIds", JSON.stringify(next.map((b) => b.entry_id)));
    const { ok } = await reorderShelfBooksAction(fd).catch(() => ({ ok: false }));
    if (ok) return router.refresh();
    setBooks(was);
    showNote({ text: "Couldn't save that order. Try again.", problem: true });
  }

  function move(from: number, to: number) {
    if (from === to || from < 0 || to < 0 || to >= books.length) return;
    const next = [...books];
    next.splice(to, 0, ...next.splice(from, 1));
    void saveOrder(next, books);
  }

  async function takeOff(entry: ShelfBook) {
    const was = books;
    setBooks(books.filter((b) => b.entry_id !== entry.entry_id));
    const fd = new FormData();
    fd.set("shelfId", shelf.id);
    fd.set("entryIds", JSON.stringify([entry.entry_id]));
    const { ok, was: places } = await takeOffShelfAction(fd).catch(() => ({ ok: false, was: [] }));
    if (ok) {
      showNote({
        text: `${entry.book.title} is off this shelf. It stays in your library.`,
        act: places.length > 0 ? { label: "Undo", run: () => putBack(entry, places) } : undefined,
      });
      return router.refresh();
    }
    setBooks(was);
    showNote({ text: "Couldn't take it off. Try again.", problem: true });
  }

  async function putBack(entry: ShelfBook, places: Parameters<typeof putBackOnShelfAction>[1]) {
    const { ok } = await putBackOnShelfAction(shelf.id, places).catch(() => ({ ok: false }));
    if (!ok) showNote({ text: `Couldn't put ${entry.book.title} back. Try again.`, problem: true });
    router.refresh();
  }

  return (
    <SectionCard id="books" title="Books" aside={books.length > 1 ? <span className="hidden text-xs text-ink-faint lg:inline">Drag to reorder</span> : null}>
      {books.length === 0 ? (
        <p className="text-sm text-ink-muted">No books on this shelf yet.</p>
      ) : (
        <ol className="-my-3 flex flex-col divide-y divide-line">
          {books.map((entry, i) => {
            const id = entry.entry_id ?? entry.book.id;
            return (
              <li
                key={id}
                // The whole row drags, as a book does in the Library; not while its note is being typed.
                draggable={editing !== id}
                onDragStart={(e) => {
                  e.dataTransfer.setData(MIME, id);
                  e.dataTransfer.effectAllowed = "move";
                  setDragging(id);
                }}
                onDragEnd={() => {
                  setDragging(null);
                  setOver(null);
                }}
                onDragOver={(e) => {
                  if (!e.dataTransfer.types.includes(MIME)) return;
                  e.preventDefault();
                  setOver(i);
                }}
                onDrop={(e) => {
                  const from = books.findIndex((b) => (b.entry_id ?? b.book.id) === e.dataTransfer.getData(MIME));
                  e.preventDefault();
                  setDragging(null);
                  setOver(null);
                  move(from, i);
                }}
                className={cn("flex items-start gap-3 py-3", over === i && dragging !== id && "rounded-lg bg-accent-soft shadow-[0_0_0_6px_var(--accent-soft)]", dragging === id && "opacity-60")}
              >
                <ShelfBookRow
                  entry={entry}
                  number={shelf.numbered ? i + 1 : undefined}
                  filterProfanity={filterProfanity}
                  under={
                    editing === id ? (
                      <NoteEditor shelfId={shelf.id} entry={entry} onDone={() => setEditing(null)} />
                    ) : (
                      <button type="button" className="self-start text-sm font-semibold text-accent hover:underline" onClick={() => setEditing(id)}>
                        {entry.note ? "Edit" : "Add a note"}
                      </button>
                    )
                  }
                  trailing={
                    <span className="cursor-grab">
                      <Popover
                        ariaLabel={`Move ${entry.book.title}`}
                        floating
                        menu
                        panelClassName="w-56"
                        buttonClassName="tap-target grid size-8 shrink-0 place-items-center rounded-full text-ink-faint transition-colors hover:bg-surface-sunken hover:text-ink"
                        label={<Grip />}
                      >
                        <MoreMenuItem onSelect={() => move(i, i - 1)}>Move up</MoreMenuItem>
                        <MoreMenuItem onSelect={() => move(i, i + 1)}>Move down</MoreMenuItem>
                        <MoreMenuItem onSelect={() => move(i, 0)}>Move to the top</MoreMenuItem>
                        <MoreMenuItem onSelect={() => move(i, books.length - 1)}>Move to the end</MoreMenuItem>
                        <MoreMenuItem danger onSelect={() => void takeOff(entry)}>
                          Take off this shelf
                        </MoreMenuItem>
                      </Popover>
                    </span>
                  }
                />
              </li>
            );
          })}
        </ol>
      )}
      {add && <div className="flex border-t border-line pt-3">{add}</div>}
    </SectionCard>
  );
}

function Grip() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="currentColor">
      {[5, 10, 15].flatMap((y) => [7, 13].map((x) => <circle key={`${x}-${y}`} cx={x} cy={y} r="1.4" />))}
    </svg>
  );
}

/** Your note on one book: a line or two on why it's here. Saving it empty takes it off. */
function NoteEditor({ shelfId, entry, onDone }: { shelfId: string; entry: ShelfBook; onDone: () => void }) {
  const router = useRouter();
  const [note, setNote] = useState(entry.note ?? "");
  const [problem, setProblem] = useState<string | null>(null);
  const [saving, start] = useTransition();
  return (
    <form
      className="flex flex-col gap-2 pt-1"
      onSubmit={(e) => {
        e.preventDefault();
        if (!entry.entry_id || saving) return;
        start(async () => {
          const { error } = await setShelfNoteAction(shelfId, entry.entry_id!, note).catch(() => ({ error: "Couldn't save the note. Try again." }));
          if (error) return setProblem(error);
          onDone();
          router.refresh();
        });
      }}
    >
      <Textarea
        value={note}
        onChange={(e) => setNote(e.target.value)}
        maxLength={SHELF_NOTE_MAX}
        rows={2}
        autoFocus
        aria-label={`Note on ${entry.book.title}`}
        placeholder="Why it's on this shelf"
        className="min-h-16"
      />
      {problem && <ErrorText>{problem}</ErrorText>}
      <div className="flex items-center gap-2">
        <Button type="submit" size="sm" disabled={saving}>
          {saving ? "Saving…" : "Save"}
        </Button>
        <Button type="button" size="sm" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
        <span className="ml-auto text-xs text-ink-faint tabular-nums">{note.length > SHELF_NOTE_MAX - 60 ? `${note.length}/${SHELF_NOTE_MAX}` : ""}</span>
      </div>
    </form>
  );
}

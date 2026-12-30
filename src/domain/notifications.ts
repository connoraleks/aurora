/**
 * Notifications: kinds, settings groups and how each one reads.
 *
 * The database stores structured data (names, titles, a spoiler-safe snippet); this turns it
 * into words for the in-app list, push and email, in the reader's own time zone and with
 * their profanity filter. The iPhone app mirrors this in ios/Aurora/Notifications/AppNotification.swift.
 */
import { ACHIEVEMENTS } from "./achievements";
import { daysText } from "./book-lending";
import { clubGoalPath, clubGoalTitle } from "./club-goals";
import { planAmount } from "./finish-by";
import { duelTitle, questTitle, type DuelMetric } from "./competition";
import { formatDay } from "./days";
import { formatMeetingTime } from "./meetings";
import { displayText } from "./moderation";
import { reachPercent } from "./progress";

export const NOTIFICATION_KINDS = [
  "friend_request",
  "friend_accepted",
  "reply",
  "discussion",
  "meeting_new",
  "meeting_changed",
  "meeting_cancelled",
  "meeting_reminder",
  "round_nominating",
  "round_voting",
  "nomination_removed",
  "poll",
  "club_read",
  "member_joined",
  "cheer",
  "report",
  "club_invite",
  "club_owner",
  "duel_challenge",
  "duel_accepted",
  "duel_result",
  "club_quest",
  "club_goal",
  "feedback",
  "guestbook",
  "recommendation",
  "recommendation_added",
  "spot_note",
  "spot_note_reached",
  "buddy_invite",
  "buddy_joined",
  "buddy_week",
  "finish_behind",
  "message",
  "club_message",
  "message_reply",
  "loan_request",
  "loan_lent",
  "loan_asked_back",
  "loan_due",
  "loan_past_due",
  "loan_more_time",
  "loan_returned",
  "file_request",
  "file_lent",
  "file_asked_back",
  "review_reply",
  "friend_review",
  "shelf_reply",
  "shelf_suggestion",
  "shelf_suggestion_added",
  "shelf_copied",
] as const;
export type NotificationKind = (typeof NOTIFICATION_KINDS)[number];

/** Messages wait in Social > Messages, never in the bell's list (app.is_message_kind). */
export const isMessageKind = (kind: string): boolean => kind === "message" || kind === "club_message" || kind === "message_reply";

/** The groups people switch on and off in Settings → Notifications. */
/** Social → Friends, "Friend activity": where cheer notifications and Home's cheers line lead. */
export const CHEERS_PATH = "/friends#activity";

export const NOTIFY_CATEGORIES = ["messages", "replies", "discussion", "meetings", "clubs", "friends", "cheers", "reviews", "goals"] as const;
export type NotifyCategory = (typeof NOTIFY_CATEGORIES)[number];
/** Messages never go by email, so they have no switch for it. */
export const EMAILED_CATEGORIES: readonly NotifyCategory[] = NOTIFY_CATEGORIES.filter((c) => c !== "messages");
export type NotifyChannel = "push" | "email";
export type NotifyPrefs = Record<NotifyCategory, Record<NotifyChannel, boolean>>;

export const CATEGORY_LABELS: Record<NotifyCategory, { label: string; hint: string }> = {
  messages: { label: "Messages", hint: "From friends, and the first new one in a club's chat. Mute any chat from its menu." },
  replies: { label: "Replies to you", hint: "When someone answers your comment, your review or a shelf you shared." },
  discussion: { label: "Club discussions", hint: "New posts you can read without spoilers. Several posts fold into one." },
  meetings: { label: "Meetings", hint: "New, moved and canceled meetings, and a reminder the day before." },
  clubs: { label: "Club news", hint: "Votes, polls, the next club read, finished quests, club goals, being made a club's owner, and new members (for admins)." },
  friends: { label: "Friends and invites", hint: "Friend requests, duels, club invites, guestbook notes, books and notes friends send you, buddy reads, books you lend and borrow, books friends suggest for your shelves, and when someone accepts your request." },
  cheers: { label: "Cheers", hint: "When friends cheer your reading." },
  reviews: { label: "Friends' reviews", hint: "When a friend writes a review. Off, their reviews still show in Friends, under Activity." },
  goals: { label: "Your goals", hint: "When you fall behind on a book you want to finish by a date." },
};

/**
 * Push for everything but cheers (one per thread until you've read it); email only for what's
 * worth an email: replies, meetings and friend requests. Everything always shows in the app,
 * except friends' new reviews: those are news only for people who switch them on (the
 * database sends none otherwise), and sit in Friends > Activity either way.
 */
export const DEFAULT_NOTIFY_PREFS: NotifyPrefs = {
  messages: { push: true, email: false },
  replies: { push: true, email: true },
  discussion: { push: true, email: false },
  meetings: { push: true, email: true },
  clubs: { push: true, email: false },
  friends: { push: true, email: true },
  cheers: { push: false, email: false },
  reviews: { push: false, email: false },
  goals: { push: true, email: false },
};

export function categoryOf(kind: string): NotifyCategory {
  if (isMessageKind(kind)) return "messages";
  if (kind === "reply" || kind === "review_reply" || kind === "shelf_reply") return "replies";
  if (kind === "friend_review") return "reviews";
  if (kind === "discussion") return "discussion";
  if (kind.startsWith("meeting_")) return "meetings";
  if (kind === "friend_request" || kind === "friend_accepted" || kind === "club_invite" || kind === "guestbook" || kind.startsWith("duel_")) return "friends";
  if (kind === "recommendation" || kind === "recommendation_added" || kind.startsWith("spot_note") || kind.startsWith("buddy_") || kind.startsWith("loan_") || kind.startsWith("file_")) return "friends";
  // A book a friend suggests for your shelf, their yes to yours, and a copy somebody saved.
  if (kind === "shelf_suggestion" || kind === "shelf_suggestion_added" || kind === "shelf_copied") return "friends";
  if (kind === "cheer") return "cheers";
  if (kind === "finish_behind") return "goals";
  return "clubs";
}

/** Stored settings (any shape) merged over the defaults. */
export function notifyPrefs(stored: unknown): NotifyPrefs {
  const out = structuredClone(DEFAULT_NOTIFY_PREFS);
  if (!stored || typeof stored !== "object") return out;
  for (const category of NOTIFY_CATEGORIES) {
    const entry = (stored as Record<string, unknown>)[category];
    if (!entry || typeof entry !== "object") continue;
    for (const channel of ["push", "email"] as const) {
      const value = (entry as Record<string, unknown>)[channel];
      if (typeof value === "boolean") out[category][channel] = value;
    }
  }
  return out;
}

export function wants(prefs: NotifyPrefs, kind: string, channel: NotifyChannel): boolean {
  // Reports only go to the people who run Book Worms, who have to act on them within a day:
  // always pushed and emailed, whatever their settings.
  if (kind === "report") return true;
  // Feedback is for operators too: a push (folded while unread), never an email.
  if (kind === "feedback") return channel === "push";
  // Private words don't go by email, even if the setting was saved some other way.
  if (isMessageKind(kind) && channel === "email") return false;
  return prefs[categoryOf(kind)][channel];
}

export interface NotificationRow {
  id: string;
  kind: NotificationKind | string;
  club_id: string | null;
  subject_id: string | null;
  data: NotificationData;
  created_at: string;
  updated_at: string;
  read_at: string | null;
}

export interface NotificationData {
  actor_name?: string;
  /** buddy_week: what the week covers, which week of how many, and its last day. */
  label?: string;
  week?: number;
  weeks?: number;
  ends_on?: string;
  /** finish_behind: the day to finish by, what that takes a day now, and false when the book isn't started. */
  finish_by?: string;
  started?: boolean;
  per_day?: number;
  per_day_unit?: "pages" | "minutes" | "percent";
  actor_ids?: string[];
  count?: number;
  username?: string;
  club_name?: string;
  book_title?: string;
  book_id?: string;
  club_book_id?: string;
  comment_id?: string;
  snippet?: string;
  /** A note waiting at a spot: where in the book (never its words). */
  percent?: number | string;
  /** Guestbook: the page's owner (the person notified), for the link. */
  profile_username?: string;
  anchor_label?: string | null;
  meeting_id?: string;
  title?: string;
  starts_at?: string;
  timezone?: string;
  location?: string | null;
  round_title?: string;
  nominations_per_member?: number;
  /** An admin went back from voting to nominations. */
  reopened?: boolean;
  /** A removed nomination: whether another book can go in ("nominating") or not. */
  round_status?: string;
  question?: string;
  status?: string;
  from_vote?: boolean;
  emoji?: string;
  reason?: string;
  subject_type?: string;
  /** feedback: where it was sent from. */
  platform?: "web" | "ios" | "android";
  source?: "app" | "testflight";
  /** Duels: what decides it, how long, and how it ended for the person being told. */
  metric?: string;
  length_days?: number | null;
  result?: "won" | "lost" | "draw";
  /** Club quests. */
  quest_kind?: "pages" | "halfway";
  target?: number;
  month?: string | null;
  /** Club goals: set or reached, for which year, counting books or pages (target above). */
  goal_event?: "set" | "reached";
  year?: number;
  goal_kind?: "books" | "pages";
  /** Cheers on an achievement carry its key instead of a book. */
  achievement_key?: string | null;
  /** Lending: the day a book goes back, and who is next on its waitlist. */
  due_on?: string | null;
  next_name?: string | null;
  /** Book files lent in a club: for how many days, offline. */
  days?: number;
  /** A cheer or a reply on a finished, rated or reviewed book: the copy, which part, and whose it is. */
  user_book_id?: string;
  part?: string;
  reviewer_id?: string;
  reviewer_name?: string;
  /** A reply: true for the reviewer (or the shelf's owner), false for somebody else who wrote in the thread. */
  yours?: boolean;
  /** A cheer, a reply, a suggestion or a saved copy of a shelf: which shelf, and whose it is. */
  collection_id?: string;
  shelf_name?: string;
  owner_id?: string;
  owner_name?: string;
  /** A suggestion the owner added: its place, on a numbered shelf. */
  number?: number | null;
}

export interface DescribeOptions {
  /** The reader's time zone for meeting times; falls back to the organiser's. */
  timeZone?: string | null;
  filterProfanity?: boolean;
}

export interface NotificationText {
  title: string;
  body: string | null;
  /** Where tapping it goes (a path on the website; the app maps it to a screen). */
  href: string;
}

export const REPORT_REASONS: Record<string, string> = {
  spam: "Spam",
  harassment: "Harassment",
  hate: "Hate speech",
  sexual: "Sexual content",
  spoilers: "Unmarked spoilers",
  piracy: "Piracy",
  other: "Other",
};

const CHEER_EMOJI: Record<string, string> = { clap: "👏", fire: "🔥", party: "🎉" };

/** What a cheer or a reply was about: "review", "rating" or "finish" (domain/reviews, reviewPart). */
function reviewPartWord(part: string | undefined): string {
  return part === "rating" || part === "finish" ? part : "review";
}

function others(n: number): string {
  return n === 1 ? "1 other" : `${n} others`;
}

function people(data: NotificationData): number {
  return Math.max(1, data.actor_ids?.length ?? 1);
}

/** "January 9" */
const longDay = (date: string) => formatDay(date, { month: "long", day: "numeric" });

function meetingWhen(data: NotificationData, opts: DescribeOptions): string | null {
  if (!data.starts_at) return null;
  const zone = opts.timeZone || data.timezone || "UTC";
  return formatMeetingTime(data.starts_at, zone, { withZone: !opts.timeZone });
}

export function describeNotification(n: Pick<NotificationRow, "kind" | "club_id" | "subject_id" | "data">, opts: DescribeOptions = {}): NotificationText {
  const d = n.data ?? {};
  const filter = opts.filterProfanity ?? true;
  const actor = d.actor_name ?? "Someone";
  const club = d.club_name ?? "your club";
  const book = d.book_title ?? "the book";
  const count = d.count ?? 1;
  const clubPath = n.club_id ? `/clubs/${n.club_id}` : "/clubs";
  const snippet = d.snippet ? displayText(d.snippet, filter) : null;
  const discussionPath = d.club_book_id ? `${clubPath}/books/${d.club_book_id}` : clubPath;
  // Notes and recommendations from friends live in the book page's "Friends" row in More.
  const bookPath = d.book_id ? `/books/${d.book_id}#friends` : "/friends";
  const lendPath = d.book_id ? `/books/${d.book_id}#lend` : "/shelf?shelf=lending";
  const borrowPath = d.book_id ? `/books/${d.book_id}` : "/friends/lending";
  const libraryPath = d.book_id && n.club_id ? `${clubPath}/library?book=${d.book_id}` : clubPath;
  const buddyPath = n.subject_id ? `/buddy-reads/${n.subject_id}` : "/friends";
  const commentPath = d.comment_id ? `${discussionPath}#comment-${d.comment_id}` : discussionPath;
  // A review with its replies (a finished, rated or reviewed copy).
  const reviewPath = d.user_book_id ? `/reviews/${d.user_book_id}` : CHEERS_PATH;
  // A shelf's own page (domain/shelves, shelfPath).
  const shelfPath = d.collection_id ? `/shelves/${d.collection_id}` : CHEERS_PATH;
  const shelf = d.shelf_name ? displayText(d.shelf_name, filter) : "a shelf";

  switch (n.kind) {
    case "friend_request":
      return { title: `${actor} sent you a friend request`, body: null, href: "/friends" };
    case "friend_accepted":
      return { title: `${actor} accepted your friend request`, body: null, href: d.username ? `/people/${d.username}` : "/friends" };
    case "message":
    case "club_message":
    case "message_reply": {
      return {
        title: n.kind === "message" ? actor : n.kind === "message_reply" ? `${actor} replied to you in ${club}` : `${actor} in ${club}`,
        // No words when it's tied to a book: the reader may not have got there.
        body: snippet ?? "Sent a message about a book",
        href: n.subject_id ? `/messages/${n.subject_id}` : "/messages",
      };
    }
    case "guestbook": {
      const who = people(d);
      return {
        title: who <= 1 ? (count <= 1 ? `${actor} signed your guestbook` : `${actor} left ${count} notes in your guestbook`) : `${actor} and ${others(who - 1)} signed your guestbook`,
        body: count <= 1 ? snippet : null,
        href: d.profile_username ? `/people/${d.profile_username}#guestbook` : "/home",
      };
    }
    case "recommendation":
      return { title: `${actor} thinks you'd like ${book}`, body: snippet, href: bookPath };
    case "recommendation_added":
      return { title: `${actor} added ${book} to their library`, body: "You recommended it.", href: d.book_id ? `/books/${d.book_id}` : "/friends" };
    case "spot_note":
      return {
        title: `${actor} left you a note in ${book}`,
        body: d.percent != null ? `It opens when you reach ${reachPercent(Number(d.percent))}%.` : "It opens when you get there.",
        href: bookPath,
      };
    case "spot_note_reached":
      return { title: `You reached ${actor}'s note in ${book}`, body: snippet, href: bookPath };
    case "buddy_invite":
      return { title: `${actor} invited you to buddy read ${book}`, body: "Join to see each other's progress.", href: buddyPath };
    case "buddy_joined": {
      const who = people(d);
      return { title: who <= 1 ? `${actor} joined your buddy read of ${book}` : `${actor} and ${others(who - 1)} joined your buddy read of ${book}`, body: null, href: buddyPath };
    }
    case "buddy_week": {
      const by = d.ends_on ? `by ${formatDay(d.ends_on, { weekday: "short", month: "short", day: "numeric" })}` : "";
      const which = d.week && d.weeks ? `Week ${d.week} of ${d.weeks}` : "A new week";
      const body = [d.label, by].filter(Boolean).join(", ");
      return { title: `${which} starts in your buddy read of ${book}`, body: body ? `${body}.` : null, href: buddyPath };
    }
    case "finish_behind": {
      const by = d.finish_by ? longDay(d.finish_by) : null;
      return {
        // "Behind" is wrong for a book that isn't started (a date on a Want to read book).
        title: d.started === false ? `Time to start ${book}` : `You're a little behind in ${book}`,
        body: d.per_day && by ? `${planAmount(d.per_day, d.per_day_unit ?? "pages")} a day gets you there by ${by}.` : null,
        href: d.book_id ? `/books/${d.book_id}#finish` : "/goals",
      };
    }
    // Lending: the owner's news opens the book's "Lend this copy" row, the borrower's its page.
    case "loan_request":
      return { title: `${actor} would like to borrow ${book}`, body: snippet ? `“${snippet}”` : "Say yes when you're ready to hand it over.", href: lendPath };
    case "loan_lent":
      return { title: `${actor} is lending you ${book}`, body: d.due_on ? `It goes back by ${longDay(d.due_on)}.` : "There's no return date.", href: borrowPath };
    case "loan_asked_back":
      return { title: `${actor} would like ${book} back`, body: snippet ? `“${snippet}”` : "Give it back when you next see each other.", href: borrowPath };
    case "loan_due":
      return { title: `${book} goes back to ${actor} soon`, body: d.due_on ? `By ${longDay(d.due_on)}. Still reading? You can keep it two more weeks.` : null, href: borrowPath };
    case "loan_past_due":
      return { title: `${actor} still has ${book}`, body: d.due_on ? `It was due back ${longDay(d.due_on)}.` : null, href: lendPath };
    case "loan_more_time":
      return { title: `${actor} is keeping ${book} a little longer`, body: d.due_on ? `Now due back ${longDay(d.due_on)}. You can still ask for it back.` : null, href: lendPath };
    case "loan_returned":
      return { title: `${actor} gave ${book} back`, body: d.next_name ? `${d.next_name} is next on the waitlist.` : null, href: lendPath };
    // Book files a club lends: all of it is answered on the book in the club's library.
    case "file_request":
      return { title: `${actor} asks to borrow ${book} for ${daysText(d.days ?? 1)}`, body: "To read offline. You may not be able to open it until they're done.", href: libraryPath };
    case "file_lent":
      return { title: `${actor} lent you ${book} for ${daysText(d.days ?? 1)}`, body: "Save it in the iPhone app to read offline.", href: libraryPath };
    case "file_asked_back":
      return { title: `${actor} would like ${book} back`, body: "It leaves your phone the next time you open Book Worms.", href: libraryPath };
    case "club_invite":
      return { title: `${actor} invited you to join ${club}`, body: "Accept or decline in Social.", href: "/clubs" };
    case "club_owner":
      return {
        // No name when it came from someone who deleted their account.
        title: d.actor_name ? `${actor} made you the owner of ${club}` : `You're now the owner of ${club}`,
        body: "You can choose its admins and change anything in Club settings.",
        href: clubPath,
      };
    case "reply":
      return { title: `${actor} replied to you about ${book}`, body: snippet, href: commentPath };
    case "discussion": {
      const who = people(d);
      const title =
        count <= 1
          ? `${actor} posted about ${book}`
          : who === 1
            ? `${actor} posted ${count} times about ${book}`
            : `${actor} and ${others(who - 1)} posted about ${book}`;
      return { title, body: snippet ? `${club}: ${snippet}` : club, href: count <= 1 ? commentPath : discussionPath };
    }
    case "meeting_new":
    case "meeting_changed":
    case "meeting_reminder": {
      const when = meetingWhen(d, opts);
      const where = d.location ? ` · ${d.location}` : "";
      const name = d.title ?? "Meeting";
      const title =
        n.kind === "meeting_new"
          ? `New meeting in ${club}: ${name}`
          : n.kind === "meeting_changed"
            ? `${name} has changed`
            : `Coming up: ${name}`;
      return {
        title,
        body: when ? `${when}${where}` : club,
        href: d.meeting_id ? `${clubPath}/meetings/${d.meeting_id}` : `${clubPath}/meetings`,
      };
    }
    case "meeting_cancelled": {
      const when = meetingWhen(d, opts);
      return { title: `${d.title ?? "A meeting"} was canceled`, body: when ? `${club} · was ${when}` : club, href: `${clubPath}/meetings` };
    }
    case "round_nominating": {
      const per = d.nominations_per_member;
      return {
        title: `Nominations are open${d.reopened ? " again" : ""} in ${club}`,
        body: `${d.round_title ?? "Next book"}${per ? `: suggest up to ${per} book${per === 1 ? "" : "s"}` : ""}`,
        href: `${clubPath}/vote`,
      };
    }
    case "round_voting":
      return { title: `Voting is open in ${club}`, body: d.round_title ?? null, href: `${clubPath}/vote` };
    case "nomination_removed":
      return {
        title: `${actor} removed ${book} from the vote in ${club}`,
        body: d.round_status === "nominating" ? "You can nominate another book." : (d.round_title ?? null),
        href: `${clubPath}/vote`,
      };
    case "poll":
      return { title: `${actor} started a poll in ${club}`, body: d.question ? displayText(d.question, filter) : null, href: `${clubPath}/polls` };
    case "club_read": {
      const title = d.from_vote
        ? `${book} won the vote in ${club}`
        : d.status === "current"
          ? `${club} is now reading ${book}`
          : `${club} added ${book} to its reading list`;
      return { title, body: d.status === "current" && d.finish_by ? `Finish by ${longDay(d.finish_by)}` : null, href: discussionPath };
    }
    case "member_joined": {
      const who = people(d);
      return {
        title: who <= 1 ? `${actor} joined ${club}` : `${actor} and ${others(who - 1)} joined ${club}`,
        body: null,
        href: who <= 1 && d.username ? `/people/${d.username}` : clubPath,
      };
    }
    case "review_reply": {
      const who = people(d);
      const names = who <= 1 ? actor : `${actor} and ${others(who - 1)}`;
      const what = `${reviewPartWord(d.part)} of ${book}`;
      // The reviewer is told about "your review"; somebody else who wrote in the thread hears whose it is.
      const title = d.yours !== false
        ? `${names} replied to your ${what}`
        : who <= 1 && d.actor_ids?.[0] === d.reviewer_id
          ? `${actor} replied on their ${what}`
          : `${names} also replied to ${d.reviewer_name ?? "a friend"}'s ${what}`;
      return { title, body: count <= 1 ? snippet : null, href: reviewPath };
    }
    case "shelf_reply": {
      const who = people(d);
      const names = who <= 1 ? actor : `${actor} and ${others(who - 1)}`;
      // The owner is told about "your shelf"; somebody else who wrote in the thread hears whose it is.
      const title = d.yours !== false
        ? `${names} replied on your shelf ${shelf}`
        : who <= 1 && d.actor_ids?.[0] === d.owner_id
          ? `${actor} replied on their shelf ${shelf}`
          : `${names} also replied on ${d.owner_name ?? "a friend"}'s shelf ${shelf}`;
      return { title, body: count <= 1 ? snippet : null, href: d.collection_id ? `${shelfPath}#replies` : shelfPath };
    }
    case "shelf_suggestion": {
      const who = people(d);
      const title = who > 1
        ? `${actor} and ${others(who - 1)} suggested books for your shelf ${shelf}`
        : count <= 1
          ? `${actor} suggested a book for your shelf ${shelf}`
          : `${actor} suggested ${count} books for your shelf ${shelf}`;
      // The book, then why it belongs: "The Goblin Emperor. All kindness and court gossip."
      const body = count <= 1 && d.book_title ? [d.book_title, snippet].filter(Boolean).join(". ") : null;
      return { title, body, href: d.collection_id ? `${shelfPath}#suggestions` : shelfPath };
    }
    case "shelf_suggestion_added":
      return {
        title: `${actor} added your suggestion to ${shelf}`,
        body: d.book_title ? (d.number ? `${d.book_title} is number ${d.number}.` : `${d.book_title} is on the shelf now.`) : null,
        href: shelfPath,
      };
    case "shelf_copied": {
      const who = people(d);
      return { title: who <= 1 ? `${actor} saved a copy of your shelf ${shelf}` : `${actor} and ${others(who - 1)} saved a copy of your shelf ${shelf}`, body: null, href: shelfPath };
    }
    case "friend_review":
      return {
        title: count <= 1 ? `${actor} reviewed ${book}` : `${actor} reviewed ${count} books`,
        body: null,
        href: count <= 1 ? reviewPath : CHEERS_PATH,
      };
    case "cheer": {
      const who = people(d);
      const emoji = d.emoji ? `${CHEER_EMOJI[d.emoji] ?? ""} ` : "";
      if (d.user_book_id) {
        const what = `${reviewPartWord(d.part)} of ${book}`;
        return { title: who <= 1 ? `${emoji}${actor} cheered your ${what}` : `${emoji}${actor} and ${others(who - 1)} cheered your ${what}`, body: null, href: reviewPath };
      }
      if (d.collection_id) {
        return { title: who <= 1 ? `${emoji}${actor} cheered your shelf ${shelf}` : `${emoji}${actor} and ${others(who - 1)} cheered your shelf ${shelf}`, body: null, href: shelfPath };
      }
      if (d.achievement_key) {
        const name = ACHIEVEMENTS[d.achievement_key]?.name ?? "achievement";
        return {
          title: who <= 1 ? `${emoji}${actor} cheered your ${name} stamp` : `${emoji}${actor} and ${others(who - 1)} cheered your ${name} stamp`,
          body: null,
          href: CHEERS_PATH,
        };
      }
      return {
        title: who <= 1 ? `${emoji}${actor} cheered your reading` : `${emoji}${actor} and ${others(who - 1)} cheered your reading`,
        body: d.book_title ?? null,
        href: CHEERS_PATH,
      };
    }
    case "duel_challenge":
    case "duel_accepted": {
      const what = duelTitle({ metric: (d.metric ?? "pages") as DuelMetric, length_days: d.length_days ?? 7 }, d.book_title);
      return {
        title: n.kind === "duel_challenge" ? `${actor} challenged you to a duel` : `${actor} accepted your duel`,
        body: n.kind === "duel_challenge" ? `${what}. Accept or decline in Social.` : `${what}. It starts now.`,
        href: "/friends/league",
      };
    }
    case "duel_result":
      return {
        title:
          d.result === "won"
            ? `You won your duel with ${actor}`
            : d.result === "draw"
              ? `Your duel with ${actor} ended in a draw`
              : `Your duel with ${actor} is over`,
        body: d.result === "lost" ? `${actor} took this one. Rematch?` : null,
        href: "/friends/league",
      };
    case "club_quest":
      return {
        title: `${club} completed a quest`,
        body: questTitle({ kind: d.quest_kind ?? "pages", month: d.month ?? null, target: d.target ?? 0, book_title: d.book_title ?? null }),
        href: clubPath,
      };
    case "club_goal": {
      const year = d.year ?? new Date().getUTCFullYear();
      const goal = clubGoalTitle({ kind: d.goal_kind ?? "books", target: d.target ?? 0, year });
      return {
        title: d.goal_event === "reached" ? `${club} reached its ${year} goal` : `${actor} set a ${year} goal for ${club}`,
        body: d.goal_event === "reached" ? `${goal}. Well read, everyone.` : `${goal}. Everything you read counts.`,
        href: n.club_id ? clubGoalPath(n.club_id, d.year) : "/goal",
      };
    }
    case "report": {
      const about = d.subject_type === "user" ? "a person" : d.subject_type === "review_reply" ? "a reply to a review" : d.subject_type === "shelf_reply" ? "a reply under a shelf" : d.subject_type === "guestbook" ? "a guestbook note" : d.subject_type === "friend_note" ? "a note between friends" : d.subject_type === "message" ? "a message" : d.subject_type ? `a ${d.subject_type}` : "something";
      return {
        title: count <= 1 ? `New report about ${about}` : `${count} new reports to review`,
        body: count <= 1 && d.reason ? `Reason: ${REPORT_REASONS[d.reason] ?? d.reason}. Review it within 24 hours.` : "Review them within 24 hours.",
        href: "/reports",
      };
    }
    case "feedback":
      return {
        title:
          count > 1
            ? `${count} new feedback notes`
            : d.source === "testflight"
              ? "New TestFlight feedback"
              : `New feedback from the ${d.platform === "web" ? "website" : d.platform === "android" ? "Android app" : "iPhone app"}`,
        body: count <= 1 && d.snippet ? `“${d.snippet}”` : "Read them in the inbox.",
        href: "/reports#feedback",
      };
    default:
      return { title: "Something new in Book Worms", body: null, href: "/notifications" };
  }
}

/** "now", "5m", "2h", "3d", "4w" — the list's short age. */
/**
 * What Home's New for you card lists: unread notifications, less cheers while the cheers
 * line under the greeting shows them (the same cheers twice on one screen). They stay in
 * the bell's list. Mirrors NewForYou.items on iPhone.
 */
export function newForYouRows<T extends Pick<NotificationRow, "kind" | "read_at">>(rows: T[], skipCheers: boolean): T[] {
  return rows.filter((n) => !n.read_at && !(skipCheers && n.kind === "cheer"));
}

export function shortAge(iso: string, now: number = Date.now()): string {
  const minutes = Math.max(0, Math.floor((now - new Date(iso).getTime()) / 60_000));
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days}d`;
  return `${Math.floor(days / 7)}w`;
}

export interface NotificationItem extends NotificationText {
  id: string;
  kind: string;
  age: string;
  unread: boolean;
}

export function toItems(rows: NotificationRow[], opts: DescribeOptions = {}, now: number = Date.now()): NotificationItem[] {
  return rows.map((n) => ({
    ...describeNotification(n, opts),
    id: n.id,
    kind: n.kind,
    age: shortAge(n.updated_at, now),
    unread: !n.read_at,
  }));
}

/**
 * What the database answers about lending book files (20270405000200_book_file_lending.sql,
 * 20270405000400_one_copy_each.sql), checked as it arrives. Apart from book-lending.ts, so the words can go to the browser without zod.
 */

import { z } from "zod";

export const FILE_FORMATS = ["ebook", "comic", "audiobook"] as const;
export type FileFormat = (typeof FILE_FORMATS)[number];

/** Who has it: open right now, or on their phone until a day. No name when you may not see what they read. */
const readerSchema = z.object({ user_id: z.string().nullable(), name: z.string().nullable(), offline_until: z.string().nullable(), wanted: z.boolean() });
export type FileReader = z.infer<typeof readerSchema>;

const requestSchema = z.object({ id: z.string(), user_id: z.string(), name: z.string(), days: z.number() });
/** "Can I borrow this for 3 days?" */
export type OfflineRequest = z.infer<typeof requestSchema>;

const fileSchema = z.object({
  id: z.string(),
  format: z.enum(FILE_FORMATS),
  /** Nobody has it. */
  free: z.boolean(),
  owner_id: z.string(),
  readers: z.array(readerSchema),
  /** What you asked its owner, and their answer. */
  my_request: z.object({ days: z.number(), status: z.enum(["asked", "allowed", "declined"]) }).nullable(),
  /** Who is waiting for an answer. Only its owner is told. */
  requests: z.array(requestSchema).nullable(),
  book: z.object({
    id: z.string(),
    title: z.string(),
    authors: z.array(z.string()),
    published_year: z.number().nullable(),
    cover_url: z.string().nullable(),
  }),
});
/** A member's book the club may open: one copy. The others' of the same book are files of their own (`sharedCopies`). */
export type ClubFile = z.infer<typeof fileSchema>;

const clubFilesSchema = z.object({ can_lend: z.boolean(), files: z.array(fileSchema) });

/** `club_book_files()`. */
export interface ClubFiles {
  canLend: boolean;
  files: ClubFile[];
}

/** What the database answered; nothing to lend when it's something else, or not live yet. */
export function parseClubFiles(data: unknown): ClubFiles {
  const found = clubFilesSchema.safeParse(data);
  return found.success ? { canLend: found.data.can_lend, files: found.data.files } : { canLend: false, files: [] };
}

const sharedBookSchema = z.object({
  id: z.string(),
  title: z.string(),
  format: z.enum(FILE_FORMATS),
  clubs: z.array(z.string()),
  /** Why no club can open it right now: you keep it private, or lending is off. */
  paused: z.enum(["private", "off"]).nullable(),
});
/** A book of yours that a club may open. */
export type SharedBook = z.infer<typeof sharedBookSchema>;
/** `my_shared_books()`. */
export const parseSharedBooks = (data: unknown): SharedBook[] => z.array(sharedBookSchema).safeParse(data).data ?? [];

const operatorSchema = z.object({
  is_on: z.boolean(),
  every_club: z.boolean(),
  /** Copies in use right now. */
  open: z.number(),
  clubs: z.array(z.object({ id: z.string(), name: z.string(), allowed: z.boolean() }).loose()),
});
/** `operator_book_lending()`: the switch, for the people who run Book Worms. */
export type OperatorLending = z.infer<typeof operatorSchema>;
export const parseOperatorLending = (data: unknown): OperatorLending | null => operatorSchema.safeParse(data).data ?? null;

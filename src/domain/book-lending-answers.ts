/**
 * What the database answers about lending book files (20270404000300_book_file_lending.sql), checked
 * as it arrives. Apart from book-lending.ts, so the words can go to the browser without zod.
 */

import { z } from "zod";

export const FILE_FORMATS = ["ebook", "comic", "audiobook"] as const;
export type FileFormat = (typeof FILE_FORMATS)[number];

const borrowerSchema = z.object({ id: z.string(), user_id: z.string(), name: z.string(), due_at: z.string(), recalled: z.boolean() });
/** Somebody who has one of your copies. */
export type Borrower = z.infer<typeof borrowerSchema>;

const fileSchema = z.object({
  id: z.string(),
  format: z.enum(FILE_FORMATS),
  copies: z.number(),
  free: z.number(),
  owner_id: z.string(),
  /** When the first copy has to be back. Null when none is with a clubmate. */
  back_by: z.string().nullable(),
  my_loan: z.object({ id: z.string(), due_at: z.string(), open: z.boolean() }).nullable(),
  /** Who has one. Only its owner is told. */
  loans: z.array(borrowerSchema).nullable(),
  book: z.object({
    id: z.string(),
    title: z.string(),
    authors: z.array(z.string()),
    published_year: z.number().nullable(),
    cover_url: z.string().nullable(),
  }),
});
/** A member's book the club may borrow. */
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

const operatorSchema = z.object({
  is_on: z.boolean(),
  every_club: z.boolean(),
  clubs: z.array(z.object({ id: z.string(), name: z.string(), allowed: z.boolean() }).loose()),
});
/** `operator_book_lending()`: the switch, for the people who run Book Worms. */
export type OperatorLending = z.infer<typeof operatorSchema>;
export const parseOperatorLending = (data: unknown): OperatorLending | null => operatorSchema.safeParse(data).data ?? null;

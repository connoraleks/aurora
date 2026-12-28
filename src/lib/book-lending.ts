import "server-only";

import { parseClubFiles, parseOperatorLending, parseSharedBooks, type ClubFiles, type OperatorLending, type SharedBook } from "@/domain/book-lending-answers";
import { createClient } from "@/lib/supabase/server";

/** What a club's members lend each other. Nothing before its migration is live. */
export async function getClubFiles(clubId: string): Promise<ClubFiles> {
  const { data, error } = await (await createClient()).rpc("club_book_files", { p_club: clubId });
  return parseClubFiles(error ? null : data);
}

/** The books you share with any club, for Settings. */
export async function getSharedBooks(): Promise<SharedBook[]> {
  const { data, error } = await (await createClient()).rpc("my_shared_books");
  return parseSharedBooks(error ? null : data);
}

/** The switch, for the people who run Book Worms; null for anyone else. */
export async function getOperatorLending(): Promise<OperatorLending | null> {
  const { data, error } = await (await createClient()).rpc("operator_book_lending");
  return error ? null : parseOperatorLending(data);
}

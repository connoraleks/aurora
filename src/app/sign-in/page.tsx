import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { inviteCodeFromPath } from "@/domain/invites";
import { appStoreBanner } from "@/domain/site";
import { previewInvite } from "@/lib/club-invite-preview";
import { getAuthProviders } from "@/lib/auth-providers";
import { bookIdFromNext, bookPreviewTitle, SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { safeNextPath } from "@/lib/safe-next";
import { createClient } from "@/lib/supabase/server";
import { SignInForm } from "./sign-in-form";

// Signed-out visitors (and the bots that build link previews) reach shared book links here,
// as /sign-in?next=/books/<id>. Name the book so the preview isn't a generic sign-in page.
export async function generateMetadata({ searchParams }: PageProps<"/sign-in">): Promise<Metadata> {
  const params = await searchParams;
  const bookId = bookIdFromNext(safeNextPath(typeof params.next === "string" ? params.next : null));
  if (!bookId) return { title: "Sign in" };
  const supabase = await createClient();
  const { data } = await supabase.rpc("book_link_preview", { p_book_id: bookId });
  const book = (data as { title: string; authors: string[]; cover_url: string | null }[] | null)?.[0];
  if (!book) return { title: "Sign in" };

  const title = bookPreviewTitle(book.title, book.authors ?? []);
  const description = "See it on Book Worms: track it in print, ebook or audiobook and read it with your club.";
  const images = book.cover_url ? [{ url: book.cover_url, alt: `Cover of ${book.title}` }] : undefined;
  return {
    title: { absolute: `${title} · Book Worms` },
    // With the app installed, Safari's banner opens the book in it.
    itunes: appStoreBanner(`/books/${bookId}`),
    description,
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: `/books/${bookId}`, ...(images ? { images } : {}) },
    // A tall cover reads best as a small card; without one, the big site image is better.
    twitter: images
      ? { card: "summary", title, description, images }
      : { card: "summary_large_image", title, description },
  };
}

export default async function SignInPage({ searchParams }: PageProps<"/sign-in">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const error = typeof params.error === "string" ? params.error : null;
  // Came from a club invite: name the club, so a new person knows why they're signing in.
  const [providers, invite] = await Promise.all([getAuthProviders(), previewInvite(inviteCodeFromPath(next) ?? "")]);

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <SignInForm
          next={next}
          initialError={error}
          joiningClub={invite?.club_name ?? null}
          // Apple on the web needs a Services ID and a secret Apple expires every 6 months, so it is
          // opt-in. The iPhone app uses native Sign in with Apple, which needs neither.
          appleEnabled={providers.apple && process.env.AUTH_APPLE_ON_WEB === "true"}
          googleEnabled={providers.google}
        />
      </div>
    </main>
  );
}

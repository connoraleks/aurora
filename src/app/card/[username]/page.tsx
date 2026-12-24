import type { Metadata } from "next";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { BookplateMark } from "@/components/bookplate";
import { Wordmark } from "@/components/brand";
import { PageBackdrop, ThemedHeader, themeClasses, themeStyle } from "@/components/profile-space";
import { PublicPageBooks } from "@/components/public-page";
import { Avatar } from "@/components/ui/avatar";
import { ButtonLink } from "@/components/ui/button";
import { inviteDevice, type InviteDevice } from "@/domain/invites";
import { publicLibraryCard, usernameFromPath, type PublicPage } from "@/domain/public-page";
import { libraryCardFacts } from "@/domain/share-card";
import { APP_STORE_URL, SUPPORT_EMAIL, appStoreBanner } from "@/domain/site";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { getPublicPage } from "@/lib/public-page";
import { getViewer } from "@/lib/supabase/server";

/**
 * What someone without an account sees at /people/<name> (src/proxy.ts sends them here; the
 * address bar keeps the reader's own address). A page that's closed and a name nobody has look
 * the same, so the address never says which.
 */

const pathOf = (username: string) => `/people/${username}`;

export async function generateMetadata({ params }: PageProps<"/card/[username]">): Promise<Metadata> {
  const page = await getPublicPage((await params).username);
  // Meant for the people it's shared with, not for search results.
  const robots = { index: false, follow: false };
  if (!page) return { title: "Reader page", robots };
  const title = `${page.name}'s library card`;
  const description = [page.headline, page.books > 0 && `${page.books.toLocaleString("en-US")} ${page.books === 1 ? "book" : "books"} read`, "See what they're reading on Book Worms."]
    .filter(Boolean)
    .join(" · ");
  const images = [{ url: `/card/${page.username}/picture`, width: 1080, height: 1080, alt: title }];
  return {
    title: { absolute: `${title} · Book Worms` },
    description,
    robots,
    alternates: { canonical: pathOf(page.username) },
    itunes: appStoreBanner(pathOf(page.username)),
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: pathOf(page.username), images },
    twitter: { card: "summary_large_image", title, description, images },
  };
}

export default async function PublicPersonPage({ params }: PageProps<"/card/[username]">) {
  const { username } = await params;
  const [viewer, page, headerList] = await Promise.all([getViewer(), getPublicPage(username), headers()]);
  // Signed in, the reader's full page is the better one.
  const name = usernameFromPath(pathOf(username));
  if (viewer) redirect(name ? pathOf(name) : "/home");
  const device = inviteDevice(headerList.get("user-agent"));
  if (!page) return <Closed next={pathOf(name ?? username)} device={device} />;

  return (
    <div data-theme-root className={`min-h-dvh ${themeClasses(page.space.theme)}`} style={themeStyle(page.space.theme)}>
      <PageBackdrop space={page.space} />
      <div className="mx-auto flex max-w-5xl flex-col gap-6 px-5 py-6">
        <header className="flex items-center justify-between gap-4">
          <Wordmark />
          <ButtonLink href={`/sign-in?next=${encodeURIComponent(pathOf(page.username))}`} variant="secondary" size="sm">
            Sign in
          </ButtonLink>
        </header>
        <main id="main" tabIndex={-1} className="flex flex-col gap-8">
          <PublicHeader page={page} />
          <PublicPageBooks page={page} />
          <MakeYourOwn device={device} />
        </main>
        <footer className="pb-6 text-sm text-ink-muted">
          <a href={`mailto:${SUPPORT_EMAIL}?subject=${encodeURIComponent(`Report: ${pathOf(page.username)}`)}`} className="tap-target underline underline-offset-4">
            Report this page
          </a>
        </footer>
      </div>
    </div>
  );
}

function PublicHeader({ page }: { page: PublicPage }) {
  const [handle, ...facts] = libraryCardFacts(publicLibraryCard(page), true);
  return (
    <ThemedHeader>
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center">
        <div className="flex shrink-0 items-center gap-3">
          {(page.avatarUrl || !page.bookplate) && <Avatar name={page.name} src={page.avatarUrl} size="lg" />}
          {page.bookplate && <BookplateMark plate={page.bookplate} size={56} owner={page.name} />}
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <h1 className="font-page text-3xl font-semibold tracking-tight">{page.name}</h1>
          <p className="text-sm text-ink-muted">{handle}</p>
          <p className="text-ink">{facts.join(" · ")}</p>
        </div>
      </div>
    </ThemedHeader>
  );
}

/** The way in for someone who followed a friend's card here. */
function MakeYourOwn({ device }: { device: InviteDevice }) {
  return (
    <section aria-labelledby="make-your-own" className="glass flex flex-col gap-4 rounded-[28px] p-card">
      <div className="flex flex-col gap-1.5">
        <h2 id="make-your-own" className="font-page text-2xl font-semibold tracking-tight">
          Make your own library card
        </h2>
        <p className="text-ink-muted">Book Worms keeps track of what you read in print, ebook or audiobook, and lets you read along with friends. It&apos;s free.</p>
      </div>
      <div className="flex flex-wrap gap-3">
        <ButtonLink href="/sign-in" size="lg">
          Get started
        </ButtonLink>
        {device !== "android" && (
          <ButtonLink href={APP_STORE_URL} variant="secondary" size="lg">
            Get the iPhone app
          </ButtonLink>
        )}
      </div>
    </section>
  );
}

function Closed({ next, device }: { next: string; device: InviteDevice }) {
  return (
    <main id="main" tabIndex={-1} className="mx-auto flex min-h-dvh w-full max-w-xl flex-col justify-center gap-6 px-5 py-12">
      <Wordmark />
      <section className="glass flex flex-col gap-4 rounded-[28px] p-card">
        <div className="flex flex-col gap-1.5">
          <h1 className="font-display text-2xl font-semibold tracking-tight">This page isn&apos;t open to everyone</h1>
          <p className="text-ink-muted">If it&apos;s a friend&apos;s page, sign in to see what they share with you.</p>
        </div>
        <div>
          <ButtonLink href={`/sign-in?next=${encodeURIComponent(next)}`} variant="secondary" size="lg">
            Sign in
          </ButtonLink>
        </div>
      </section>
      <MakeYourOwn device={device} />
    </main>
  );
}

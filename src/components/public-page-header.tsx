import { Wordmark } from "@/components/brand";
import { ButtonLink } from "@/components/ui/button";

/**
 * The top of a page somebody without an account can open from a link: our name, and the way in.
 * `next` is where signing in brings them back to. Signed in, only the name, which leads Home.
 */
export function PublicPageHeader({ next, signedIn = false }: { next?: string; signedIn?: boolean }) {
  return (
    <header className="flex items-center justify-between gap-4">
      <Wordmark href={signedIn ? "/home" : "/"} />
      {!signedIn && (
        <ButtonLink href={next ? `/sign-in?next=${encodeURIComponent(next)}` : "/sign-in"} variant="secondary" size="sm">
          Sign in
        </ButtonLink>
      )}
    </header>
  );
}

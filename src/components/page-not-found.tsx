import { Button, ButtonLink } from "@/components/ui/button";
import { Input } from "@/components/ui/field";

/**
 * Shown for a link that leads nowhere (an old address, a book or club that's gone or private).
 * It hands you Search and a way home, so a broken link isn't a dead end.
 */
export function PageNotFound({ home = "/home" }: { home?: string }) {
  return (
    <div className="mx-auto flex w-full max-w-md flex-col items-center gap-5 px-5 py-16 text-center">
      <h1 className="font-display text-3xl font-semibold tracking-tight text-ink">We can&apos;t find that page</h1>
      <p className="text-sm text-ink-muted">The link may be old, or it&apos;s something only its members can see. Search for what you were after.</p>
      <form action="/search" role="search" className="flex w-full gap-2">
        <Input type="search" name="q" aria-label="Search" placeholder="Search Book Worms" className="h-11" />
        <Button type="submit">Search</Button>
      </form>
      <ButtonLink href={home} variant="secondary">
        Go home
      </ButtonLink>
    </div>
  );
}

import { ButtonLink } from "@/components/ui/button";
import type { InviteDevice } from "@/domain/invites";
import { APP_STORE_URL } from "@/domain/site";

/** The way in for someone who followed a friend's link to a page that needs no account. */
export function MakeYourOwn({ device }: { device: InviteDevice }) {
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

import type { ReactNode } from "react";
import { ButtonLink } from "@/components/ui/button";
import type { InviteDevice } from "@/domain/invites";
import { APP_STORE_URL } from "@/domain/site";

/**
 * The way in for someone who followed a friend's link to a page that needs no account.
 * `next`: where a new account lands. `appFirst`: on an iPhone the app is the main button.
 */
export function JoinBookWorms({ device, title, next, appFirst = false, children }: { device: InviteDevice; title: string; next?: string; appFirst?: boolean; children: ReactNode }) {
  const leadsWithApp = appFirst && device === "iphone";
  const web = (
    <ButtonLink key="web" href={next ? `/sign-in?next=${encodeURIComponent(next)}` : "/sign-in"} variant={leadsWithApp ? "secondary" : "primary"} size="lg">
      {leadsWithApp ? "Join on the web" : "Get started"}
    </ButtonLink>
  );
  const app = device !== "android" && (
    <ButtonLink key="app" href={APP_STORE_URL} variant={leadsWithApp ? "primary" : "secondary"} size="lg">
      Get the iPhone app
    </ButtonLink>
  );
  return (
    <section aria-labelledby="join-book-worms" className="glass flex flex-col gap-4 rounded-[28px] p-card">
      <div className="flex flex-col gap-1.5">
        <h2 id="join-book-worms" className="font-page text-2xl font-semibold tracking-tight">
          {title}
        </h2>
        <p className="text-ink-muted">{children}</p>
      </div>
      <div className="flex flex-wrap gap-3">{leadsWithApp ? [app, web] : [web, app]}</div>
    </section>
  );
}

export function MakeYourOwn({ device }: { device: InviteDevice }) {
  return (
    <JoinBookWorms device={device} title="Make your own library card">
      Book Worms keeps track of what you read in print, ebook or audiobook, and lets you read along with friends. It&apos;s free.
    </JoinBookWorms>
  );
}

import type { Metadata } from "next";
import { PageHeader } from "@/components/ui/page-header";
import { WhatsNewItems } from "@/components/whats-new";
import { releaseLabel, releasesFor } from "@/domain/whats-new";
import { WHATS_NEW } from "@/domain/whats-new-list";

export const metadata: Metadata = { title: "What's new" };

/** Every update's highlights, newest first (the pop-up shows what is new to you, once). */
export default function WhatsNewPage() {
  const releases = releasesFor("web", WHATS_NEW);
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-8">
      <PageHeader eyebrow="Book Worms" title={<>What&apos;s <em>new</em></>} />
      {releases.map((release, i) => {
        // Several updates can land on one day: the date is shown once, above the first of them.
        const sameDay = i > 0 && releaseLabel(releases[i - 1]) === releaseLabel(release);
        return (
          <section key={release.id} className={sameDay ? "-mt-5 flex flex-col gap-3" : "flex flex-col gap-3"}>
            <h2
              id={`release-${release.id}`}
              className={sameDay ? "sr-only" : "text-xs font-medium tracking-[0.08em] text-ink-muted uppercase"}
            >
              {releaseLabel(release)}
            </h2>
            <WhatsNewItems items={release.items} />
          </section>
        );
      })}
    </div>
  );
}

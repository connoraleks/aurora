import type { Metadata } from "next";
import { PageHeader } from "@/components/ui/page-header";
import { WhatsNewItems } from "@/components/whats-new";
import { releaseLabel, releasesFor } from "@/domain/whats-new";

export const metadata: Metadata = { title: "What's new" };

/** Every update's highlights, newest first (the popup shows only the latest, once). */
export default function WhatsNewPage() {
  const releases = releasesFor("web");
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-8">
      <PageHeader eyebrow="Book Worms" title={<>What&apos;s <em>new</em></>} />
      {releases.map((release) => (
        <section key={release.id} aria-labelledby={`release-${release.id}`} className="flex flex-col gap-3">
          <h2 id={`release-${release.id}`} className="text-xs font-medium tracking-[0.08em] text-ink-muted uppercase">
            {releaseLabel(release)}
          </h2>
          <WhatsNewItems items={release.items} />
        </section>
      ))}
    </div>
  );
}

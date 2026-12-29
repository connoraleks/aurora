import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { ReviewFeedRow } from "@/components/review-feed-row";
import { BackLink } from "@/components/ui/back-link";
import { Card } from "@/components/ui/card";
import { noteTime } from "@/domain/profile-space";
import { getMyProfile, getReviewThread } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Review" };

/**
 * One reader's finished, rated or reviewed book with every reply under it: where "replied to
 * your review" and "cheered your review" lead. The same thread opens in place under the review
 * in Friends > Activity and on the book's page.
 */
export default async function ReviewPage({ params }: PageProps<"/reviews/[id]">) {
  const { id } = await params;
  const [thread, viewer, me] = await Promise.all([getReviewThread(id), getViewer(), getMyProfile()]);
  if (!thread || !viewer) notFound();
  const { review, replies } = thread;
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <CoverBackdrop book={review.book} />
      <BackLink href="/friends#activity" label="Friends" />
      <Card className="p-card">
        <ReviewFeedRow as="div" card={review} viewerId={viewer.id} filterProfanity={me?.filter_profanity ?? true} time={noteTime(review.at)} replies={replies} />
      </Card>
    </div>
  );
}

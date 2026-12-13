"use client";

import { useState, useTransition } from "react";
import { rateBookAction } from "../actions";
import { RatingInput } from "./review-form";

/**
 * The stars under a finished book: one tap saves the rating, no form to open. Moods, pace
 * and a written review stay in the review form.
 */
export function QuickRate({ shelfId, bookId, initial }: { shelfId: string; bookId: string; initial: number | null }) {
  const [rating, setRating] = useState(initial);
  const [error, setError] = useState<string | null>(null);
  const [, start] = useTransition();

  function pick(next: number | null) {
    const before = rating;
    setRating(next);
    setError(null);
    start(async () => {
      const res = await rateBookAction(shelfId, bookId, next);
      if (res.error) {
        setRating(before);
        setError(res.error);
      }
    });
  }

  return (
    <div className="flex flex-col items-end gap-1">
      <RatingInput value={rating} onChange={pick} />
      {error && (
        <span role="alert" className="text-xs text-danger">
          {error}
        </span>
      )}
    </div>
  );
}

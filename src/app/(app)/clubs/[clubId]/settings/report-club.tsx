"use client";

import { useState } from "react";
import { ReportForm } from "@/components/report-button";
import { Button } from "@/components/ui/button";

/** Report this club to the Book Worms team, for members who can't change it themselves. */
export function ReportClub({ clubId }: { clubId: string }) {
  const [open, setOpen] = useState(false);
  if (open) return <ReportForm subjectType="club" subjectId={clubId} onCancel={() => setOpen(false)} />;
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="text-sm text-ink-muted">Tell the Book Worms team about a problem with this club.</p>
      <Button size="sm" variant="secondary" onClick={() => setOpen(true)}>
        Report club
      </Button>
    </div>
  );
}

import type { ReactNode } from "react";
import { Card } from "@/components/ui/card";
import { cn } from "@/lib/cn";

/**
 * A glass card with a small serif title and an optional note or action beside it: the
 * building block of a book's page, and of Social. Same as BookPageCard in the iPhone app.
 */
export function SectionCard({
  id,
  title,
  aside,
  className,
  children,
}: {
  id?: string;
  title: string;
  aside?: ReactNode;
  className?: string;
  children: ReactNode;
}) {
  return (
    <Card id={id} className={cn("flex scroll-mt-24 flex-col gap-3 p-card", className)}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <h2 className="font-display text-lg font-semibold tracking-tight text-ink">{title}</h2>
        {aside}
      </div>
      {children}
    </Card>
  );
}

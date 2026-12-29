"use client";

import { useState, type ReactNode } from "react";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { cn } from "@/lib/cn";

const ORDERS = [
  { key: "most", label: "Most read" },
  { key: "best", label: "Highest rated" },
] as const;

/**
 * A card of Your books in numbers that ranks the same things two ways: genres or authors, most
 * read or highest rated. Both lists come drawn from the server; this only shows one.
 */
export function RankedCard({
  title,
  most,
  best,
  bestEmpty,
  footer,
}: {
  title: string;
  most: ReactNode;
  /** Null when nothing has enough rated books yet. */
  best: ReactNode | null;
  /** What to say then. */
  bestEmpty: string;
  footer?: ReactNode;
}) {
  const [order, setOrder] = useState<(typeof ORDERS)[number]["key"]>("most");
  return (
    <Card>
      <CardHeader className="flex-wrap items-center">
        <CardTitle>{title}</CardTitle>
        <div role="group" aria-label={`${title} by`} className="inline-flex rounded-full border border-line p-0.5">
          {ORDERS.map((o) => (
            <button
              key={o.key}
              type="button"
              aria-pressed={order === o.key}
              onClick={() => setOrder(o.key)}
              className={cn(
                "min-h-9 rounded-full px-3 text-sm font-medium transition-colors sm:min-h-8",
                order === o.key ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {o.label}
            </button>
          ))}
        </div>
      </CardHeader>
      <CardBody className="flex flex-col gap-3">
        {order === "most" ? most : (best ?? <p className="text-sm text-ink-muted">{bestEmpty}</p>)}
        {footer}
      </CardBody>
    </Card>
  );
}

/** A list that shows its first few rows, and the rest once asked. */
export function FirstRows({ rows, first = 5, more }: { rows: ReactNode[]; first?: number; more: string }) {
  const [all, setAll] = useState(false);
  const shown = all ? rows : rows.slice(0, first);
  return (
    <>
      <ul className="flex flex-col divide-y divide-line">{shown}</ul>
      {rows.length > first && !all && (
        <button
          type="button"
          onClick={() => setAll(true)}
          className="tap-target self-start text-sm font-semibold text-accent hover:underline"
        >
          {more}
        </button>
      )}
    </>
  );
}

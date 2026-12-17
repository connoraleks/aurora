import type { ReactNode } from "react";

/** `lead` sits before the words: a club's emblem beside its name. */
export function PageHeader({
  eyebrow,
  title,
  description,
  actions,
  lead,
}: {
  eyebrow?: string;
  title: ReactNode;
  description?: ReactNode;
  actions?: ReactNode;
  lead?: ReactNode;
}) {
  const words = (
    <div className="flex min-w-0 flex-col gap-1.5">
      {eyebrow && <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">{eyebrow}</p>}
      <h1 className="font-display text-4xl font-semibold tracking-tight text-balance text-ink sm:text-5xl [&_em]:font-normal">{title}</h1>
      {description && <div className="max-w-prose text-ink-muted">{description}</div>}
    </div>
  );
  return (
    <header className="flex flex-col gap-4 pb-8 sm:flex-row sm:items-end sm:justify-between">
      {lead ? (
        <div className="flex min-w-0 items-center gap-4">
          {lead}
          {words}
        </div>
      ) : (
        words
      )}
      {actions && <div className="flex shrink-0 gap-2">{actions}</div>}
    </header>
  );
}

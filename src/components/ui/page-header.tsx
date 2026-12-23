import type { ReactNode } from "react";
import { BackLink } from "@/components/ui/back-link";

/**
 * `lead` sits before the words: a club's emblem beside its name. `back` is the page this one
 * sits under: it takes the eyebrow's place as a link ("← The Night Owls").
 */
export function PageHeader({
  eyebrow,
  back,
  title,
  description,
  actions,
  lead,
}: {
  eyebrow?: ReactNode;
  back?: { href: string; label: string };
  title: ReactNode;
  description?: ReactNode;
  actions?: ReactNode;
  lead?: ReactNode;
}) {
  const words = (
    <div className="flex min-w-0 flex-col gap-1.5">
      {back && <BackLink href={back.href} label={back.label} />}
      {!back && eyebrow && <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">{eyebrow}</p>}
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

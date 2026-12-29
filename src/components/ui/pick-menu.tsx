import Link from "next/link";
import { menuItem } from "@/components/ui/menu";
import { Check, PickOne } from "@/components/ui/menu-icons";
import { Popover } from "@/components/ui/popover";

/** A pill with what's chosen, opening the other choices, each a link: an award's prize, its decade. */
export function PickMenu({ what, choices, chosen }: { what: string; choices: { id: string; label: string; href: string }[]; chosen: string }) {
  const now = choices.find((c) => c.id === chosen) ?? choices[0];
  return (
    // Keyed by the choice, so the panel closes when the page it leads to is there.
    <Popover
      key={now.id}
      align="left"
      menu
      ariaLabel={`${what}: ${now.label}. Choose another`}
      panelClassName="max-h-[60dvh] w-[min(16rem,calc(100vw-2rem))] overflow-y-auto"
      buttonClassName="tap-target glass inline-flex h-9 max-w-full items-center gap-2 rounded-full pr-3 pl-3.5 text-sm font-medium text-ink transition-colors hover:bg-surface-raised"
      label={
        <>
          <span className="min-w-0 truncate">{now.label}</span>
          <PickOne />
        </>
      }
    >
      {choices.map((c) => (
        <Link key={c.id} role="menuitemradio" aria-checked={c === now} href={c.href} className={menuItem}>
          {c.label}
          {c === now && <Check />}
        </Link>
      ))}
    </Popover>
  );
}

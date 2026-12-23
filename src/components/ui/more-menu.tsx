"use client";

import { Popover } from "@/components/ui/popover";
import { menuItem, menuItemDanger } from "@/components/ui/menu";
import { cn } from "@/lib/cn";

/**
 * The three-dot menu on a comment, quote, poll, note or person, as in the iPhone app: the
 * things you do now and then (edit, pin) and the ones that remove or report, kept out of the
 * row of everyday buttons so a slip of the thumb can't delete anything. `label` names whose
 * menu it is for screen readers ("More for this comment").
 */
export function MoreMenu({
  label,
  align = "right",
  className,
  children,
}: {
  label: string;
  align?: "left" | "right";
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <Popover
      ariaLabel={label}
      align={align}
      floating
      menu
      panelClassName="w-56"
      buttonClassName={cn(
        // `more-menu`: how a right-click on its row finds it (ui/right-click-menu.tsx).
        "more-menu tap-target grid size-8 shrink-0 place-items-center rounded-full text-ink-muted transition-colors hover:bg-surface-sunken hover:text-ink",
        className,
      )}
      label={
        <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="currentColor">
          <circle cx="4.5" cy="10" r="1.6" />
          <circle cx="10" cy="10" r="1.6" />
          <circle cx="15.5" cy="10" r="1.6" />
        </svg>
      }
    >
      {children}
    </Popover>
  );
}

/** A row that does something here on the page (opens an editor, asks "Delete?"). The menu closes as it's chosen. */
export function MoreMenuItem({
  danger = false,
  disabled,
  onSelect,
  children,
}: {
  danger?: boolean;
  disabled?: boolean;
  onSelect: () => void;
  children: React.ReactNode;
}) {
  return (
    <button type="button" role="menuitem" data-menu-close disabled={disabled} onClick={onSelect} className={danger ? menuItemDanger : menuItem}>
      {children}
    </button>
  );
}

/** A row that sends the form it sits in (the menu closes once it's sent). */
export function MoreMenuSubmit({ danger = false, children }: { danger?: boolean; children: React.ReactNode }) {
  return (
    <button type="submit" role="menuitem" className={danger ? menuItemDanger : menuItem}>
      {children}
    </button>
  );
}

/** A thin line between the everyday rows and the ones that remove or report. */
export function MoreMenuDivider() {
  return <div role="separator" className="my-1 border-t border-line" />;
}

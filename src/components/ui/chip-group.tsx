import { menuHeading } from "@/components/ui/menu";
import { cn } from "@/lib/cn";

/**
 * A titled group of chips in a panel (see `menuChip`): one choice out of a few short ones. In
 * the Library's options, where there's room, the title sits beside the chips instead of over them.
 */
export function ChipGroup({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div role="group" aria-label={label} className="@xl/options:flex @xl/options:items-start @xl/options:py-1">
      <p className={cn(menuHeading, "@xl/options:w-28 @xl/options:shrink-0 @xl/options:py-1.5 @xl/options:text-sm @xl/options:tracking-normal @xl/options:normal-case")}>{label}</p>
      <div className="flex flex-wrap gap-1.5 px-1.5 pb-1.5 @xl/options:min-w-0 @xl/options:flex-1 @xl/options:pb-0">{children}</div>
    </div>
  );
}

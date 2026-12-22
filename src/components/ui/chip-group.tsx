import { menuHeading } from "@/components/ui/menu";

/** A titled group of chips in a panel (see `menuChip`): one choice out of a few short ones. */
export function ChipGroup({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div role="group" aria-label={label}>
      <p className={menuHeading}>{label}</p>
      <div className="flex flex-wrap gap-1.5 px-1.5 pb-1.5">{children}</div>
    </div>
  );
}

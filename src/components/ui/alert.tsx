import type { ReactNode } from "react";
import { ErrorSignal } from "@/components/usage-stats";
import { cn } from "@/lib/cn";

const tones = {
  info: "bg-surface-sunken text-ink border-line",
  success: "bg-success-soft text-success border-transparent",
  danger: "bg-danger-soft text-danger border-transparent",
} as const;

export function Alert({ tone = "info", children, className }: { tone?: keyof typeof tones; children: ReactNode; className?: string }) {
  return (
    <div role={tone === "danger" ? "alert" : "status"} className={cn("rounded-xl border px-4 py-3 text-sm", tones[tone], className)}>
      {/* Usage stats count that an error appeared on this screen, never what it said. */}
      {tone === "danger" && <ErrorSignal />}
      {children}
    </div>
  );
}

"use client";

import { useState } from "react";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";

type Ask = Omit<Parameters<typeof AskFirst>[0], "onCancel" | "fields">;

/**
 * What an admin can do with the open round: move it on, which has a button, and what undoes
 * things, which waits in the three-dot menu. Each asks first, in place of the row. `ready` is
 * when everyone has had their turn: the button leads then.
 */
export function RoundAdmin({ fields, ready, next, back, cancel }: { fields: Record<string, string>; ready: boolean; next: Ask; back?: Ask; cancel: Ask }) {
  const [asking, setAsking] = useState<Ask | null>(null);
  return (
    <div className="flex items-center justify-between gap-3 border-t border-line pt-5">
      {asking ? (
        <AskFirst {...asking} fields={fields} onCancel={() => setAsking(null)} />
      ) : (
        <>
          <Button size="sm" variant={ready ? "primary" : "secondary"} onClick={() => setAsking(next)}>
            {next.confirmLabel}
          </Button>
          <MoreMenu label="More for this round">
            {back && <MoreMenuItem onSelect={() => setAsking(back)}>Back to nominations</MoreMenuItem>}
            <MoreMenuItem danger onSelect={() => setAsking(cancel)}>
              Cancel round
            </MoreMenuItem>
          </MoreMenu>
        </>
      )}
    </div>
  );
}

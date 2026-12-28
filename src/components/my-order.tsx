"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useMemo, useTransition } from "react";
import { ARRANGE_COOKIE, serializeArrangement, type LibraryArrangement } from "@/domain/arrangement";
import { USE_MY_ORDER } from "@/domain/bookcase";

/** Another order for the bookcase: your whole Library's is kept on this device, one shelf's is in its address. */
export type OrderChoice = { arrangement: LibraryArrangement } | { href: string };

/** Puts the bookcase in another order: `remember` it, then `show` the page in it. */
export function useOrderChoice() {
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  return useMemo(() => ({
    remember(to: OrderChoice) {
      if ("arrangement" in to)
        document.cookie = `${ARRANGE_COOKIE}=${serializeArrangement(to.arrangement)}; path=/; max-age=${60 * 60 * 24 * 400}; samesite=lax`;
    },
    show(to: OrderChoice) {
      if ("href" in to) return router.replace(to.href, { scroll: false });
      // An old link's ?sort= would keep winning over the choice just made.
      if (!params.has("sort")) return router.refresh();
      const rest = new URLSearchParams(params);
      rest.delete("sort");
      const query = rest.toString();
      router.replace(query ? `${pathname}?${query}` : pathname, { scroll: false });
    },
  }), [router, pathname, params]);
}

/**
 * The line over your own bookcase while it isn't in your order: how it's sorted, and the way
 * back to My order, where books can be dragged. Matches SortNote on the iPhone.
 */
export function SortNote({ why, to }: { why: string; to: OrderChoice }) {
  const order = useOrderChoice();
  const [pending, start] = useTransition();
  return (
    <p className="-mt-2 text-sm text-ink-muted">
      {why}{" "}
      <button
        type="button"
        disabled={pending}
        onClick={() =>
          start(() => {
            order.remember(to);
            order.show(to);
          })
        }
        className="tap-target ml-1 font-medium text-ink underline underline-offset-2 disabled:opacity-(--faded)"
      >
        {USE_MY_ORDER}
      </button>
    </p>
  );
}

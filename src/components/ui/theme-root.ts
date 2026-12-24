/**
 * Where a pop-up drawn over the whole page goes. Your theme's colors (and a friend's, on their
 * page) are set on a layer inside <body>, so a pop-up put on <body> itself fell back to the
 * app's own look: a near-black menu on a teal page, with the app's own accent. It goes on the
 * nearest themed layer instead (`data-theme-root`: the app's root in (app)/layout.tsx and a
 * profile's in people/[username]/page.tsx). Those layers clip and blur nothing, so
 * `position: fixed` still means the window; never put `data-theme-root` on one that does.
 */
export function themeRoot(from?: Element | null): HTMLElement {
  return (
    from?.closest<HTMLElement>("[data-theme-root]") ??
    document.querySelector<HTMLElement>("[data-theme-root]") ??
    document.body
  );
}

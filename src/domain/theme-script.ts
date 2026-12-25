/** Where this browser remembers the theme it was last set to. */
export const THEME_KEY = "aurora-theme";

/**
 * Runs in <head> before paint so the saved theme never flashes.
 *
 * Keep it out of any "use client" file. The layout would then send a pointer to that file instead of
 * the text, React would have to wait for it inside <head>, and when it picks <head> up again it loses
 * its place and draws the whole page a second time (React error 418, now and then on any page).
 */
export const THEME_SCRIPT = `try{var t=localStorage.getItem("${THEME_KEY}");if(t==="paper"||t==="system")document.documentElement.dataset.theme=t}catch(e){}`;

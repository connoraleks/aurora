/**
 * "Make it yours", the walkthrough of the ways to customize Book Worms (web /make-it-yours, iPhone
 * MakeItYoursView). The iPhone app has the same steps in the same order, with the app icon and
 * widgets, which a website doesn't have, before "more".
 */
export type MakeItYoursStep = "theme" | "picture" | "bookcase" | "more";

/** Set once you've opened it on this device, so Getting started ticks it off. */
export const MAKE_IT_YOURS_COOKIE = "make_it_yours_opened";

import { Anton, Bebas_Neue, Cinzel, Exo_2, Fredoka, Libre_Baskerville, Oswald } from "next/font/google";
import type { SpineStyle } from "@/domain/spines";

// The type on drawn spines, by genre (src/domain/spines.ts). Only the Spines view uses them,
// so none is preloaded: a browser fetches a face the first time a spine needs it. The iPhone
// app bundles the same faces (ios/Aurora/Resources/Fonts). All SIL Open Font License.
const cinzel = Cinzel({ subsets: ["latin"], weight: "700", preload: false, display: "swap" });
const exo = Exo_2({ subsets: ["latin"], weight: "700", preload: false, display: "swap" });
const oswald = Oswald({ subsets: ["latin"], weight: "600", preload: false, display: "swap" });
const bebas = Bebas_Neue({ subsets: ["latin"], weight: "400", preload: false, display: "swap" });
const anton = Anton({ subsets: ["latin"], weight: "400", preload: false, display: "swap" });
const baskerville = Libre_Baskerville({ subsets: ["latin"], weight: "700", preload: false, display: "swap" });
const fredoka = Fredoka({ subsets: ["latin"], weight: "600", preload: false, display: "swap" });

/** The class that sets a spine style's typeface. The plain style uses the site's serif. */
export const SPINE_FONT_CLASS: Record<SpineStyle, string> = {
  engraved: cinzel.className,
  tech: exo.className,
  condensed: oswald.className,
  poster: bebas.className,
  heavy: anton.className,
  bookish: baskerville.className,
  rounded: fredoka.className,
  plain: "font-display font-semibold",
};

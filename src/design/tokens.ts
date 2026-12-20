/**
 * Design tokens as data, mirroring src/app/globals.css, so a native app
 * (SwiftUI asset catalog or a cross-platform theme) can be generated from one source.
 * Keep the two in sync when changing either.
 */
export const tokens = {
  color: {
    // Paper (light). Translucent values sit over the ambient glow.
    light: {
      bg: "#f5f0e8", surface: "rgba(255,253,249,0.72)", surfaceRaised: "#fffdf9", surfaceSunken: "rgba(33,29,24,0.06)", line: "rgba(33,29,24,0.1)", lineStrong: "rgba(33,29,24,0.2)", fieldEdge: "rgba(33,29,24,0.52)",
      primary: "#211d18", primaryInk: "#f7f3ec",
      ink: "#211d18", inkMuted: "#5f564c", inkFaint: "#6c6359",
      accent: "#a24b26", accentHover: "#8a3f1f", accentInk: "#fffaf5", accentSoft: "#f6e4d9",
      success: "#2b7149", warning: "#8f580d", danger: "#b42318", focus: "#7b5ea7",
    },
    // Night (default): near-black, glass panels, cream pill buttons.
    dark: {
      bg: "#0e0c0b", surface: "rgba(255,255,255,0.05)", surfaceRaised: "#1b1816", surfaceSunken: "rgba(255,255,255,0.07)", line: "rgba(255,255,255,0.1)", lineStrong: "rgba(255,255,255,0.2)", fieldEdge: "rgba(255,255,255,0.34)",
      primary: "#f4efe4", primaryInk: "#1d1611",
      ink: "#f4efe4", inkMuted: "rgba(244,239,228,0.66)", inkFaint: "rgba(244,239,228,0.56)",
      accent: "#f0b768", accentHover: "#f5c787", accentInk: "#1d1611", accentSoft: "rgba(240,183,104,0.14)",
      success: "#7fd0a0", warning: "#f0b768", danger: "#f28b7d", focus: "#b8a2e0",
      glow: ["#7a3b2a", "#3b3a6b", "#6b4a1f"],
    },
    aurora: ["#e8a44a", "#d9645a", "#7b5ea7"],
    /** Paper starts the gradient (and draws the Streak ring) in a deeper gold, 3:1 on the page. */
    auroraPaper: ["#b9781f", "#d9645a", "#7b5ea7"],
    /** Achievement stamp metals, the same in both themes. */
    stamp: { bronze: "#c98a5a", silver: "#c9c4bb", gold: "#e8c26a" },
    /** The reader's highlight colors, the same in both themes. */
    mark: { yellow: "#f2c230", green: "#5cbf6a", blue: "#4e9bea", pink: "#f06c9b", purple: "#9b7ad8" },
  },
  radius: { sm: 6, md: 10, lg: 16, xl: 24, "2xl": 28, pill: 999 },
  font: { display: "Fraunces", sans: "Inter" },
  type: { xs: 12, sm: 14, base: 15, lg: 18, xl: 20, "2xl": 24, "3xl": 30, "4xl": 36 },
} as const;

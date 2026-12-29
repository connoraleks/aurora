/**
 * Design tokens as data, mirroring src/app/globals.css, so a native app
 * (SwiftUI asset catalog or a cross-platform theme) can be generated from one source.
 * Keep the two in sync when changing either.
 */
export const tokens = {
  color: {
    // Paper (light). Translucent values sit over the ambient glow.
    light: {
      bg: "#e6dbc9", surface: "rgba(239,231,216,0.72)", surfaceRaised: "#efe7d8", surfaceSunken: "rgba(33,29,24,0.06)", line: "rgba(33,29,24,0.1)", lineStrong: "rgba(33,29,24,0.2)", fieldEdge: "rgba(33,29,24,0.52)",
      primary: "#211d18", primaryInk: "#f7f3ec",
      ink: "#211d18", inkMuted: "#514941", inkFaint: "#5e564d",
      accent: "#8d4121", accentHover: "#79371b", accentInk: "#fffaf5", accentSoft: "#e6d0bc",
      success: "#25623f", warning: "#7c4c0b", danger: "#ab2117", focus: "#7b5ea7",
      glow: ["#f2b48f", "#c9b8e8", "#f3d08f"],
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
    /** Text, fields and chips on a page filled with a theme's color (--washed-*). */
    washed: {
      light: {
        surfaceSunken: "rgba(33,29,24,0.06)", fieldEdge: "rgba(33,29,24,0.7)", inkMuted: "#453d35", inkFaint: "#514940",
        success: "#205336", warning: "#663f09", danger: "#901c13", focus: "#513f80",
      },
      dark: {
        surfaceSunken: "rgba(0,0,0,0.18)", fieldEdge: "rgba(255,255,255,0.56)", inkMuted: "rgba(244,239,228,0.84)", inkFaint: "rgba(244,239,228,0.76)",
        success: "#99dab3", warning: "#f3c484", danger: "#f8c1b9", focus: "#d5c8ed",
      },
    },
    /** What changes when somebody asks their device for more contrast. */
    highContrast: {
      light: { line: "rgba(33,29,24,0.5)", lineStrong: "rgba(33,29,24,0.7)", fieldEdge: "rgba(33,29,24,0.7)", inkMuted: "#453d35", inkFaint: "#4a423a" },
      dark: { line: "rgba(255,255,255,0.36)", lineStrong: "rgba(255,255,255,0.56)", fieldEdge: "rgba(255,255,255,0.56)", inkMuted: "rgba(244,239,228,0.84)", inkFaint: "rgba(244,239,228,0.76)" },
    },
    aurora: ["#e8a44a", "#d9645a", "#7b5ea7"],
    /** Paper starts the gradient (and draws the Streak ring) in a deeper gold, 3:1 on the page. */
    auroraPaper: ["#a86d1c", "#d9645a", "#7b5ea7"],
    /** Achievement stamp metals, the same in both themes. */
    stamp: { bronze: "#c98a5a", silver: "#c9c4bb", gold: "#e8c26a" },
    /** The same metals where the light catches them, and where it doesn't reach. */
    stampLight: { bronze: "#efc3a0", silver: "#f3f2ee", gold: "#f9e5ad" },
    stampDark: { bronze: "#93592f", silver: "#8f8d88", gold: "#ab7d2c" },
    /** The reader's highlight colors, the same in both themes. */
    mark: { yellow: "#f2c230", green: "#5cbf6a", blue: "#4e9bea", pink: "#f06c9b", purple: "#9b7ad8" },
  },
  radius: { sm: 6, md: 10, lg: 16, xl: 24, "2xl": 28, pill: 999 },
  font: { display: "Fraunces", sans: "Inter" },
  type: { xs: 12, sm: 14, base: 15, lg: 18, xl: 20, "2xl": 24, "3xl": 30, "4xl": 36 },
} as const;

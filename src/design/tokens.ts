/**
 * Design tokens as data, mirroring src/app/globals.css, so a native app
 * (SwiftUI asset catalog or a cross-platform theme) can be generated from one source.
 * Keep the two in sync when changing either.
 */
export const tokens = {
  color: {
    light: {
      bg: "#f7f3ec", surface: "#fffdf9", surfaceSunken: "#f0eadf", line: "#e4dacb", lineStrong: "#cfc2af",
      ink: "#211d18", inkMuted: "#6b6156", inkFaint: "#9a8f82",
      accent: "#b4532a", accentHover: "#9a4522", accentInk: "#fffaf5", accentSoft: "#f6e4d9",
      success: "#2f7a4f", warning: "#a2630f", danger: "#b42318", focus: "#7b5ea7",
    },
    dark: {
      bg: "#14121a", surface: "#1c1924", surfaceSunken: "#110f16", line: "#2f2a3a", lineStrong: "#453e54",
      ink: "#f1ece4", inkMuted: "#b3aa9e", inkFaint: "#7d7469",
      accent: "#e8a44a", accentHover: "#f0b768", accentInk: "#1c1408", accentSoft: "#3a2a17",
      success: "#6cc08f", warning: "#e8b45a", danger: "#f28b7d", focus: "#b8a2e0",
    },
    aurora: ["#e8a44a", "#d9645a", "#7b5ea7"],
  },
  radius: { sm: 6, md: 10, lg: 16, xl: 24 },
  font: { display: "Fraunces", sans: "Inter" },
  type: { xs: 12, sm: 14, base: 15, lg: 18, xl: 20, "2xl": 24, "3xl": 30, "4xl": 36 },
} as const;

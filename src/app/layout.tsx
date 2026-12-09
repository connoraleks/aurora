import type { Metadata, Viewport } from "next";
import { Fraunces, Inter } from "next/font/google";
import { AmbientGlow } from "@/components/ambient-glow";
import { THEME_SCRIPT } from "@/components/theme-toggle";
import "./globals.css";

const inter = Inter({ variable: "--font-inter", subsets: ["latin"] });
const fraunces = Fraunces({
  variable: "--font-fraunces",
  subsets: ["latin"],
  style: ["normal", "italic"],
  axes: ["opsz", "SOFT"],
});

export const metadata: Metadata = {
  title: { default: "Book Worms", template: "%s · Book Worms" },
  description: "Read together with your friends, in any format.",
};

export const viewport: Viewport = {
  themeColor: "#0e0c0b",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    // data-theme is set before first paint by THEME_SCRIPT from the reader's saved choice.
    <html
      lang="en"
      data-theme="night"
      suppressHydrationWarning
      className={`${inter.variable} ${fraunces.variable} h-full antialiased`}
    >
      <head>
        <script dangerouslySetInnerHTML={{ __html: THEME_SCRIPT }} />
      </head>
      <body className="relative isolate min-h-full">
        <AmbientGlow />
        {children}
      </body>
    </html>
  );
}

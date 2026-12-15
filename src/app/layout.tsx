import type { Metadata, Viewport } from "next";
import { Fraunces, Inter } from "next/font/google";
import { AmbientGlow } from "@/components/ambient-glow";
import { THEME_SCRIPT } from "@/components/theme-toggle";
import { appStoreBanner } from "@/domain/site";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import "./globals.css";

const inter = Inter({ variable: "--font-inter", subsets: ["latin"] });
const fraunces = Fraunces({
  variable: "--font-fraunces",
  subsets: ["latin"],
  style: ["normal", "italic"],
  axes: ["opsz"],
});

const SITE_URL = "https://bookworms.live";
const DESCRIPTION =
  "Your book club's home. Log progress in print, ebook or audiobook, chat without spoilers and plan your next meetup.";

// What Discord, iMessage, Slack and X show when someone shares a link. The image is
// src/app/opengraph-image.jpg (source: docs/share-card.html), inherited by every page.
export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: { default: "Book Worms", template: "%s · Book Worms" },
  description: DESCRIPTION,
  applicationName: "Book Worms",
  // Safari on iPhone shows a "Book Worms: Get / Open" banner at the top of every page.
  itunes: appStoreBanner(),
  openGraph: {
    ...SITE_OPEN_GRAPH,
    title: "Book Worms: read together, in any format",
    description: DESCRIPTION,
    url: "/",
  },
  twitter: {
    card: "summary_large_image",
    title: "Book Worms: read together, in any format",
    description: DESCRIPTION,
  },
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
        {/* First stop for keyboard and screen reader users: past the header to the page itself. */}
        <a href="#main" className="skip-link">
          Skip to content
        </a>
        <AmbientGlow />
        {children}
      </body>
    </html>
  );
}

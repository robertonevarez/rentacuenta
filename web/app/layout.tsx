import type { Metadata, Viewport } from "next";
import { Lora } from "next/font/google";
import localFont from "next/font/local";
import { BACKGROUND_COLOR, BACKGROUND_COLOR_DARK, DESCRIPTION, PITCH, SITE_NAME, resolveSiteUrl } from "@/lib/site";
import "./tokens.css";
import "./globals.css";

const lora = Lora({
  subsets: ["latin"],
  weight: "variable",
  style: "normal",
  display: "swap",
  variable: "--font-lora",
});

// Allo 1.0.3 (OFL 1.1), vendored from github.com/joshpuckett/allo. The "Friendly" variable file
// fixes roundness at 50 and keeps the weight and optical-size axes, at half the full file's size.
const allo = localFont({
  src: "./fonts/AlloVariableFriendly.woff2",
  weight: "100 900",
  style: "normal",
  display: "swap",
  variable: "--font-allo",
  fallback: ["system-ui", "-apple-system", "Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"],
});

export const metadata: Metadata = {
  metadataBase: resolveSiteUrl(),
  title: {
    default: `${SITE_NAME}: ${PITCH}`,
    template: `%s · ${SITE_NAME}`,
  },
  description: DESCRIPTION,
  applicationName: SITE_NAME,
  openGraph: {
    type: "website",
    locale: "es_MX",
    siteName: SITE_NAME,
    title: `${PITCH}.`,
    description: DESCRIPTION,
    url: "/",
  },
  twitter: {
    card: "summary_large_image",
    title: `${PITCH}.`,
    description: DESCRIPTION,
  },
};

export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: BACKGROUND_COLOR },
    { media: "(prefers-color-scheme: dark)", color: BACKGROUND_COLOR_DARK },
  ],
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="es-MX" className={`${lora.variable} ${allo.variable}`}>
      <body>{children}</body>
    </html>
  );
}

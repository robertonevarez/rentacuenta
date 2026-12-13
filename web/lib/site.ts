export const SITE_NAME = "rentacuenta";
export const PITCH = "Paga la renta y construye tu historial de pagos";
export const DESCRIPTION =
  "Paga la renta con CoDi® y convierte cada pago en un historial confirmado por el banco y un puntaje de renta que puedes compartir con un banco o una financiera.";
/**
 * Where the invite page sends people to get the iPhone app: the TestFlight public link or the App
 * Store listing. Null until one exists; the invite page shows the download button only for a real
 * http(s) URL, so it never promises a download that isn't there.
 */
export const APP_DOWNLOAD_URL: string | null = "https://testflight.apple.com/join/EhExs3YV";

export function downloadUrl(url: string | null = APP_DOWNLOAD_URL): string | null {
  return url && /^https?:\/\//.test(url) ? url : null;
}

/**
 * Open Graph and Twitter metadata for a page. Next replaces the whole `openGraph` object of the
 * layout, so siteName, locale and type are repeated here; there is no og:url, so a private link
 * never previews as the homepage. Pages without their own opengraph-image pass the site's image,
 * which they would otherwise lose along with the layout's openGraph.
 */
export function linkPreview(title: string, description: string, image?: string) {
  // An `images` key, even undefined, would hide a page's own opengraph-image file.
  const images = image ? { images: [image] } : {};
  return {
    openGraph: { type: "website" as const, locale: "es_MX", siteName: SITE_NAME, title, description, ...images },
    twitter: { card: "summary_large_image" as const, title, description, ...images },
  };
}

/** The site's link-preview image (app/opengraph-image.tsx). */
export const SITE_OG_IMAGE = "/opengraph-image";
/** Neutral monochrome palette (docs/design-system.md): neutral gray background and near-black ink, light and dark. */
export const BACKGROUND_COLOR = "#F5F5F5";
export const BACKGROUND_COLOR_DARK = "#0A0A0A";
export const INK_COLOR = "#171717";
export const INK_SECONDARY_COLOR = "#595959";
export const BORDER_COLOR = "#E0E0E0";

/** Base URL of link previews: NEXT_PUBLIC_SITE_URL, else the production domain in a production build. */
export function resolveSiteUrl(env: Record<string, string | undefined> = process.env): URL {
  const explicit = env.NEXT_PUBLIC_SITE_URL?.trim();
  if (explicit) return new URL(explicit);
  if (env.NODE_ENV === "production") return new URL("https://rentacuenta.com");
  return new URL("http://localhost:3100");
}

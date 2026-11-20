export const SITE_NAME = "rentacuenta";
export const PITCH = "Tu renta ya es tu historial crediticio";
export const DESCRIPTION =
  "Paga la renta con CoDi y convierte cada pago en un historial confirmado por el banco y un puntaje de renta que puedes compartir con un banco o una financiera.";
/**
 * Where the invite page sends people to get the iPhone app. A placeholder until the TestFlight
 * public link or the App Store listing exists; the landing explains how to try the app meanwhile.
 */
export const APP_DOWNLOAD_URL = "/#app";
/** Neutral monochrome palette (docs/design-system.md): neutral gray background and near-black ink, light and dark. */
export const BACKGROUND_COLOR = "#F5F5F5";
export const BACKGROUND_COLOR_DARK = "#0A0A0A";
export const INK_COLOR = "#171717";
export const INK_SECONDARY_COLOR = "#595959";
export const BORDER_COLOR = "#E0E0E0";

export function resolveSiteUrl(env: Record<string, string | undefined> = process.env): URL {
  const explicit = env.NEXT_PUBLIC_SITE_URL?.trim();
  if (explicit) return new URL(explicit);
  if (env.VERCEL_ENV === "production" && env.VERCEL_PROJECT_PRODUCTION_URL) {
    return new URL(`https://${env.VERCEL_PROJECT_PRODUCTION_URL}`);
  }
  if (env.VERCEL_URL) return new URL(`https://${env.VERCEL_URL}`);
  return new URL("http://localhost:3100");
}

export const SITE_NAME = "rentacuenta";
export const PITCH = "Tu renta ya es tu historial crediticio";
export const DESCRIPTION =
  "Paga la renta con CoDi y convierte cada pago en un historial confirmado por el banco y un puntaje de renta que puedes compartir con quien te preste.";
/** Monochrome palette (docs/design-system.md): ivory background and near-black ink, light and dark. */
export const BACKGROUND_COLOR = "#F4F1EA";
export const BACKGROUND_COLOR_DARK = "#1B1A17";
export const INK_COLOR = "#1C1B18";
export const INK_SECONDARY_COLOR = "#5F5C55";
export const BORDER_COLOR = "#DCD8CE";

export function resolveSiteUrl(env: Record<string, string | undefined> = process.env): URL {
  const explicit = env.NEXT_PUBLIC_SITE_URL?.trim();
  if (explicit) return new URL(explicit);
  if (env.VERCEL_ENV === "production" && env.VERCEL_PROJECT_PRODUCTION_URL) {
    return new URL(`https://${env.VERCEL_PROJECT_PRODUCTION_URL}`);
  }
  if (env.VERCEL_URL) return new URL(`https://${env.VERCEL_URL}`);
  return new URL("http://localhost:3100");
}

import { api } from "../../convex/_generated/api";

export { api };

// The dev deployment is public information (the browser sees it anyway); it is
// only a fallback so local builds work without a .env.local.
export const DEV_CONVEX_URL = "https://glorious-crab-447.convex.cloud";

export function resolveConvexUrl(env: Record<string, string | undefined> = process.env): string {
  const raw = env.NEXT_PUBLIC_CONVEX_URL?.trim();
  if (!raw) {
    if (env.VERCEL_ENV === "production") {
      throw new Error("NEXT_PUBLIC_CONVEX_URL is not set for the production deployment.");
    }
    return DEV_CONVEX_URL;
  }
  const url = new URL(raw);
  if (url.protocol !== "https:" && url.hostname !== "127.0.0.1" && url.hostname !== "localhost") {
    throw new Error(`NEXT_PUBLIC_CONVEX_URL must use https: ${raw}`);
  }
  return raw.replace(/\/+$/, "");
}

// Options for fetchQuery / preloadQuery / fetchMutation from "convex/nextjs".
export function convexOptions() {
  return { url: resolveConvexUrl({
    NEXT_PUBLIC_CONVEX_URL: process.env.NEXT_PUBLIC_CONVEX_URL,
    VERCEL_ENV: process.env.VERCEL_ENV,
  }) };
}

"use client";

import { useSyncExternalStore } from "react";

/**
 * The token of /t/<token>, /r/<token> and /i/<token> is not known when the site is built: CloudFront
 * serves the one shell page of the route for every token (aws/stacks/web_construct.py), and the
 * shell reads the token from the address bar. Null when the path has none.
 */
export function tokenFromPath(pathname: string, prefix: "t" | "r" | "i"): string | null {
  const match = pathname.match(new RegExp(`^/${prefix}/([^/]+)`));
  if (!match) return null;
  try {
    return decodeURIComponent(match[1]);
  } catch {
    return match[1];
  }
}

const noSubscription = () => () => {};

/** `undefined` while the shell is still rendering on the server or hydrating, then the token or null. */
export function useUrlToken(prefix: "t" | "r" | "i"): string | null | undefined {
  return useSyncExternalStore(
    noSubscription,
    () => tokenFromPath(window.location.pathname, prefix),
    () => undefined,
  );
}

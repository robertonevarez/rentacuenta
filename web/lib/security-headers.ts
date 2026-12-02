/**
 * Response headers of the site. They are served by the CloudFront response headers policies in
 * aws/stacks/web_construct.py (a static export has no server to set them), which carries the same
 * values; web/lib/security-headers.test.ts and aws/tests/test_web_construct.py pin both copies.
 *
 * Token routes carry private links (tenant page, lender report, invite), so they must never leak
 * through the Referer header or end up in a search index.
 */
export const TOKEN_ROUTE_PATTERNS = ["/t/*", "/r/*", "/i/*"];

export const privateHeaders = [
  { key: "Referrer-Policy", value: "no-referrer" },
  { key: "X-Robots-Tag", value: "noindex, nofollow" },
  { key: "Cache-Control", value: "private, no-store" },
];

export const baseHeaders = [
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
];

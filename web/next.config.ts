import type { NextConfig } from "next";

// The site is a static export served from S3 + CloudFront (aws/stacks/web_construct.py). `next dev`
// stays a normal server, with rewrites that stand in for the CloudFront Function that maps
// /t/<token>, /r/<token> and /i/<token> to the one client-rendered shell of each route.
const isDev = process.env.NODE_ENV === "development";

const nextConfig: NextConfig = {
  output: isDev ? undefined : "export",
  trailingSlash: true,
  images: { unoptimized: true },
  poweredByHeader: false,
  ...(isDev
    ? {
        async rewrites() {
          return [
            { source: "/t/:token", destination: "/t" },
            { source: "/i/:token", destination: "/i" },
            { source: "/r/:token", destination: "/r" },
          ];
        },
      }
    : {}),
};

export default nextConfig;

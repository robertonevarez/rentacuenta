# rentacuenta

Tu renta ya es tu historial crediticio.

Rent payments over CoDi (via the Pey API) become a bank-confirmed rent history and a 0-100 rent score that tenants can share with lenders. Landlords get rent straight to their own bank account plus simple property management. Built for Hackatón Nacional 2026.

## Layout

- `convex/` backend: data, scheduled jobs, Pey calls, webhook, rent score
- `web/` Next.js site on Vercel: landing page, tenant page, lender report
- `ios/` SwiftUI app (one home for landlords and tenants), generated with XcodeGen
- `docs/` decisions and architecture

## Requirements

- Node 24 (see `.nvmrc`)
- Xcode 27, XcodeGen, AXe (simulator automation)

## Backend

```sh
npm ci
npm run typecheck && npm run lint && npm test
npx convex dev          # dev deployment, watches convex/
```

Pey runs in fake mode on dev (signed simulated webhooks to `/pey/webhook`). See `docs/architecture.md` for environment variables.

## Web

```sh
npm run dev -w web      # http://localhost:3100 (never 5000, 7000 or 5432)
npm run build -w web
```

`web/` is an npm workspace (Next.js 16, plain CSS), so the root `typecheck`, `lint` and `test` scripts also run it. It reads `NEXT_PUBLIC_CONVEX_URL` (see `web/.env.example`). It deploys to the Vercel project `rentacuenta` with root directory `web` and Node 24: `vercel deploy --prod` from the repo root.

Secrets (Pey API key, webhook secret, App Store Connect key) never go in git. They live in Convex environment variables and git-ignored `.env.local` files.

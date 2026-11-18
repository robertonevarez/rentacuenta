# rentacuenta

Tu renta ya es tu historial crediticio.

Rent payments over CoDi (via the Pey API) become a bank-confirmed rent history and a 0-100 rent score that tenants can share with lenders. Landlords get rent straight to their own bank account plus simple property management. Built for Hackatón Nacional 2026.

## Layout

- `convex/` backend: data, scheduled jobs, Pey calls, webhook, rent score
- `web/` Next.js site on Vercel: landing page, tenant page, lender report
- `ios/` SwiftUI app (landlord and tenant modes), generated with XcodeGen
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

Secrets (Pey API key, webhook secret, App Store Connect key) never go in git. They live in Convex environment variables and git-ignored `.env.local` files.

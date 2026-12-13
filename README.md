# rentacuenta

Tu renta ya es tu historial crediticio.

Rent payments over CoDi® (via the Pey API) become a bank-confirmed rent history and a 0-100 rent score that tenants can share with lenders. Landlords get rent straight to their own bank account plus simple property management. Built for Hackatón Nacional 2026 (Pey WordPress Bounty).

The whole project deploys to AWS with CDK: Python Lambdas behind API Gateway, DynamoDB, and the website on S3 + CloudFront.

## Layout

- `aws/` CDK app (`stacks/`), the Python backend (`lambdas/rc/`) and its tests (`tests_lambdas/`). Start with `aws/README.md` and `aws/PORTING.md`.
- `web/` Next.js static export (landing, tenant page, lender report, invites), served by CloudFront.
- `ios/` SwiftUI app (one home for landlords and tenants), generated with XcodeGen.
- `wordpress/rentacuenta/` WordPress plugin: landlords collect rent by CoDi® from their own site; tenants pay and see their puntaje there.
- `docs/` decisions and architecture. `docs/architecture.md` still describes the Convex era; the backend behaviour is the same, see `docs/aws.md` for what changed.

## Requirements

- Node 24 (see `.nvmrc`), Python 3.12, AWS CDK v2 CLI (`npx aws-cdk`)
- Xcode 27, XcodeGen, AXe (simulator automation)

## Backend

```sh
cd aws
python3 -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt -r requirements-dev.txt pytest moto
python -m pytest tests_lambdas tests -q
scripts/vendor.sh                   # APNs dependencies for the Lambda bundle
npx aws-cdk deploy RentaCuenta-dev  # see aws/README.md first
```

Pey runs in fake mode on dev (signed simulated webhooks, processed in-process). Clients call `POST <api>/rpc` with `{path, args}`; function names and shapes are the ones the apps already used.

## Web

```sh
npm run dev -w web      # http://localhost:3100 (never 5000, 7000 or 5432); NEXT_PUBLIC_API_URL points at the API
npm run build -w web    # static export to web/out, deployed by CDK
```

Secrets (Pey API key, webhook secret, PIN pepper, APNs key) never go in git. They live in AWS Secrets Manager (see `aws/README.md`) and git-ignored local files.

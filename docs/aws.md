# RentaCuenta on AWS (December 2026)

Why: Pey's WordPress Bounty ($60,000 MXN + 12 months MAX, https://pey.build/prizes#bounties) requires
that the whole project deploys with AWS CDK, APIs are Lambda + API Gateway with Python functions,
and data lives in DynamoDB. Roberto decided on 2026-12-02 to move everything. Branch: `aws`.

## What changed

| Before | Now |
| --- | --- |
| Convex functions (`convex/*.ts`) | Python functions in `aws/lambdas/rc/functions/`, same names (`charges:listForLandlord`), same args, same results, same error codes. Helpers in `aws/lambdas/rc/lib/`. |
| Convex database | One DynamoDB table (single-table design, `aws/lambdas/rc/db.py` + `schema.py`), one GSI per index slot. |
| Convex client / subscriptions | `POST <api>/rpc` `{path, args}` → `{status, value}` or `{status: "error", errorData: CODE}`. Live updates are polling (2 s while visible, 10 s after 5 min unchanged). |
| Convex crons and scheduler | EventBridge rules → worker Lambda (`rc/handlers/worker.py`), plus a 1-minute tick for scheduled jobs; zero-delay jobs run via async invoke. |
| `https://<deployment>.convex.site/pey/webhook` | `<api>/pey/webhook` (also `https://<site>/api/pey/webhook` through CloudFront). Same Standard Webhooks verification. |
| Convex env vars | Lambda env (plain settings) + Secrets Manager JSON (`PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER`, `APNS_PRIVATE_KEY`). |
| Next.js on Vercel (SSR) | Static export on S3 + CloudFront; token pages render in the browser; `/api/*` proxies to API Gateway (same origin). |
| iOS ConvexMobile | `RPCTransport` (pure Foundation) in RentacuentaCore; Info.plist key `API_URL`. |
| — | WordPress plugin `wordpress/rentacuenta/`: landlord admin (connect by celular + código, Cobros, Rentas, Cuentas) and tenant pay page / lender report shortcodes and block. |

## Known differences

- No transactions: functions validate before writing; exactly-once effects (webhook events, Pey transactions, marking a charge paid, morning pushes) use conditional-put claims. A crash between a claim and its writes needs manual recovery (an `error` webhook event is recorded).
- Link previews for `/r/<token>` are a generic static card (no per-report OG image).
- `localeCompare("es")` sorting is approximated (accent-insensitive casefold).

## Verified here

- 321 backend tests (ported from every Convex test file plus new idempotency and core tests) pass.
- End-to-end smoke through the real `/rpc` handler, on the memory backend and on DynamoDB (moto): demo seed, sign-in, tenant pays by push, simulated webhook, charge paid, score 79.8 → 83.0.
- CDK: 36 tests; `cdk synth` for dev and prod including the web distribution.
- Web: 158 tests, typecheck, lint, static build.
- WordPress plugin: php -l, PHPCS (WordPress standard) clean, 74 helper tests, smoke test in WordPress against a stub API.

## Not verified yet

- Nothing has been deployed to AWS.
- iOS was not compiled (no Xcode where it was written): run `cd ios/RentacuentaCore && swift test` and the device build in `docs/handoff.md` §7.
- APNs delivery from Lambda (HTTP/2 via vendored httpx) has not reached a real device.
- Live Pey (real 1-centavo payment) on the new webhook URL.

## Cutover checklist (Roberto)

1. AWS account + `npx aws-cdk bootstrap` (us-east-1).
2. `cd web && npm ci && npx next build`, then `aws/scripts/vendor.sh`, then `cd aws && npx aws-cdk deploy RentaCuenta-dev`.
3. Fill the secret (`aws/README.md`), seed the demo (`demo:seed`), point `ios/Config/Local.xcconfig` `API_URL` at the `ApiUrl` output, build on the iPhone.
4. Prod: deploy `RentaCuenta-prod` with `peyMode=live`, set `PEY_API_KEY`/`PEY_WEBHOOK_SECRET`, change the webhook URL in Pey's dashboard to the `WebhookUrl` output, add allowed phones, test 1 centavo.
5. Domain: ACM certificate for rentacuenta.com in us-east-1, deploy with `domainName`/`certificateArn`, then move DNS from Vercel to CloudFront.
6. WordPress: install the plugin zip on a WordPress site for the demo, connect as the landlord.

# Moving RentaCuenta from Convex/Vercel to AWS — shared contract

Why: Pey's WordPress Bounty (https://pey.build/prizes#bounties) requires that **the whole project
deploys with AWS CDK**, APIs are **Lambda + API Gateway with functions in Python**, and data lives
in **DynamoDB**. Roberto decided (2026-12-02) to move everything: backend, web, iOS client, plus a
new WordPress plugin. Submissions close 2026-12-12.

Repo root: `/home/claude/rc` (a snapshot of Roberto's repo; a local git repo, commit nothing —
the integrator commits). Read `README.md`, `docs/architecture.md` and `docs/decisions.md` for the
product. The Convex code in `convex/` is the **source of truth for behaviour**: port it faithfully,
same function names, same argument names, same return shapes, same error codes.

## The Python backend core (already built — read it first)

`aws/lambdas/rc/` — standard library + boto3 only.

| File | What |
| --- | --- |
| `runtime.py` | `@query/@mutation/@action/@internal_*("module:export", args={...})`, `Ctx` (`ctx.db`, `ctx.now()`, `ctx.scheduler`, `ctx.run_query/run_mutation/run_action`), `AppError`/`app_error(code)`. **Read its docstring: no transactions, no reactivity, use `ctx.now()`.** |
| `v.py` | Validators mirroring Convex `v.*` (`v.string()`, `v.id("charges")`, `v.optional(...)`, `v.union(v.literal("a"), ...)`, `v.object({...})`, `v.array(...)`). |
| `db.py` | Convex-like `ctx.db` on a single DynamoDB table (+ memory twin). `query(t).with_index(name, *eq, gte=..)`, `.order("desc")`, `.collect()/.first()/.unique()/.take(n)`, `.filter(pred)`, `get/insert/patch/replace/delete`, `normalize_id`, `claim(key)`. `patch` with `None` removes a field (= Convex `undefined`). |
| `schema.py` | Tables and indexes (from `convex/schema.ts`). GSI slots for CDK. |
| `env.py` | `env.get("PEY_MODE")` — Lambda env, then the Secrets Manager JSON secret. |
| `ids.py` | ULIDs (`ulid(now_ms)`, `ulid_time_ms(id)`), used for document ids. |
| `handlers/rpc.py` | `POST /rpc` (the wire protocol below). |
| `handlers/worker.py` | Crons (`CRONS` map), scheduler tick, zero-delay jobs. |
| `handlers/webhook.py` | **To be written by the payments porter**: `POST /pey/webhook`. |
| `testing.py` | `TestBackend` — the convex-test equivalent for pytest. |
| `lib/score.py`, `lib/tenant_score.py` | Already ported rent score (tests in `tests_lambdas/test_score.py`). |

Run tests: `cd /home/claude/rc/aws && python3 -m pytest tests_lambdas -q` (pytest + moto installed).

## Porting rules (backend)

- File mapping: `convex/<path>.ts` → `aws/lambdas/rc/functions/<path>.py` (e.g. `convex/pey/actions.ts`
  → `rc/functions/pey/actions.py`); `convex/lib/<x>.ts` → `aws/lambdas/rc/lib/<snake_x>.py`
  (`tenantScore.ts` → `tenant_score.py`, `demoCast.ts` → `demo_cast.py`, `appState.ts` → `app_state.py`,
  `smsCode.ts` → `sms_code.py`). `convex/pey/{types,live,fake,guards,signature,client}.ts` (non-function
  helpers) → `aws/lambdas/rc/lib/pey/<name>.py` (package `rc.lib.pey`).
- **Naming convention (so parallel porters can import each other before the code exists):**
  every exported TS function/const keeps its name converted to snake_case
  (`requireUser` → `require_user`, `MAX_AMOUNT_CENTAVOS` stays, `assertSendable` → `assert_sendable`).
  Registered function names stay the Convex paths, e.g. `@query("charges:listForLandlord")`, and the
  Python def is the snake_case export name.
- Dict keys stay camelCase exactly as in Convex (documents, args, return values).
- Convex `ctx.db.query(t).withIndex("ix", q => q.eq("a", x).eq("b", y).gte("c", z))` →
  `ctx.db.query(t).with_index("ix", x, y, gte=z)`.
- Convex `ctx.scheduler.runAfter(ms, internal.pey.actions.sendPush, args)` →
  `ctx.scheduler.run_after(ms, "pey/actions:sendPush", args)`.
- Convex `internal.x.y` calls → `ctx.run_mutation("x:y", args)` etc.
- `Date.now()` → `ctx.now()`. Mexico City dates: use `zoneinfo.ZoneInfo("America/Mexico_City")`.
- Web Crypto / `crypto.ts` → `hashlib`, `hmac`, `secrets`, `base64`.
- Fake Pey webhooks: Convex POSTs to its own `/pey/webhook`. In Python call the webhook handler
  in-process (`rc.handlers.webhook.handle(raw_body, headers)`), signed with the deployment secret,
  so it goes through the same verify + process path. Never let live mode sign simulated payments.
- APNs needs HTTP/2 + ES256 JWT. Pure-Python third-party packages are allowed ONLY for this, listed in
  `aws/requirements-lambda.txt` and installed by `aws/scripts/vendor.sh` into `aws/lambdas/_vendor/`
  (git-ignored; `rc/__init__.py` puts it on `sys.path`). Everything else: stdlib + boto3.
- Port every relevant `convex/**/*.test.ts` to `aws/tests_lambdas/test_<module>.py` with `rc.testing`.
- Money-safety guards (`convex/pey/guards.ts`) are ported exactly. Never loosen them.
- Keep comments that explain *why*; drop Convex-specific ones.

## Wire protocol for clients (iOS, web, WordPress)

`API_URL` = the API Gateway stage URL (CDK output `ApiUrl`), e.g. `https://abc.execute-api.us-east-1.amazonaws.com/prod`.
Production also serves it same-origin through CloudFront at `https://rentacuenta.com/api` (see web).

`POST {API_URL}/rpc` with JSON `{"path": "<convex path>", "args": {...}}`:

| HTTP | Body | Meaning |
| --- | --- | --- |
| 200 | `{"status":"success","value":<result>}` | ok |
| 200 | `{"status":"error","errorMessage":"<CODE>","errorData":"<CODE>"}` | app error = Convex `ConvexError<code>` (e.g. `NO_AUTORIZADO`) |
| 400 | `{"status":"error","errorMessage":"..."}` | bad request / argument validation |
| 404 | `{"status":"error","errorMessage":"Could not find public function ..."}` | unknown or internal function |
| 500 | `{"status":"error","errorMessage":"Server Error"}` | server error |

- Function paths, args and result shapes are exactly the Convex ones (`convex/*.ts`, and the iOS list
  in `ios/RentacuentaCore/Sources/RentacuentaCore/API.swift` `ConvexFunction`).
- No reactivity: a former subscription becomes **polling** the same query — every 2 s while the
  screen/tab is visible (iOS: while the app is active), emitting only when the JSON value changed;
  back off to 10 s after 5 minutes without change; stop on `NO_AUTORIZADO`.
- `POST {API_URL}/pey/webhook` — Pey's webhook (Standard Webhooks signature).
- CORS: `/rpc` answers `Access-Control-Allow-Origin: *` (no cookies; the session token is an arg).

## AWS resources (CDK)

- One DynamoDB table: `pk` (S) + `sk` (S); GSIs `gsi1`..`gsi{GSI_COUNT}` each with partition key
  `gsi<n>pk` (S), no sort key, projection ALL; on-demand; PITR; TTL attribute `ttl`.
- Lambdas (Python 3.12, arm64, code asset `aws/lambdas`):
  `api` → `rc.handlers.rpc.handler`; `webhook` → `rc.handlers.webhook.handler`;
  `worker` → `rc.handlers.worker.handler` (crons from `rc.handlers.worker.CRONS`, plus the
  `TICK_SCHEDULE` rule with input `{"job":"tick"}`; cron input `{"cron":"<name>"}`).
  `api` and `webhook` get `WORKER_FUNCTION_NAME` and permission to invoke `worker` asynchronously.
- Lambda environment (plain): `TABLE_NAME`, `SECRET_ARN`, `WORKER_FUNCTION_NAME`, `APP_ENV`
  (dev|prod), `PEY_MODE` (fake|live), `PEY_ONE_CENTAVO_ONLY` ("true"), `PEY_PUSH_EXPIRATION_SECONDS`
  ("600"), `SMS_MODE` ("static" on dev), `PUBLIC_WEB_URL`, `FAKE_PEY_AUTOPAY_SECONDS` (dev, optional),
  `APNS_ENV`, `APNS_BUNDLE_ID` (`com.rentacuenta.app`), `APNS_KEY_ID`, `APNS_TEAM_ID`, `API_BASE_URL` (may be empty).
- Secret (Secrets Manager, JSON): `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER` (generated),
  `APNS_PRIVATE_KEY`.
- Web: S3 (private) + CloudFront (OAC) serving the static Next.js export; `/api/*` behaviour →
  API Gateway origin (so the site calls `/api/rpc` same-origin); optional custom domain
  `rentacuenta.com` via context (ACM cert in us-east-1 + Route 53 or external DNS).

## Copy rules (Spanish UI, Mexico)

"arrendador" (never "casero"), "inquilino", "renta" (never "contrato"), "celular", "la app de tu
banco", "un banco o una financiera". Tagline "Tu renta cuenta." Never present a simulated payment
as a real bank approval ("Simular pago (prueba)").

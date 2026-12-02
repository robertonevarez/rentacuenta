# RentaCuenta on AWS (CDK)

The whole project deploys with **AWS CDK (Python)**: API Gateway (REST) + three Python 3.12 (arm64)
Lambdas + one DynamoDB table + Secrets Manager + EventBridge schedules + (optional) S3/CloudFront
for the static Next.js web. Money goes straight to the arrendador's CLABE via Pey; this backend
never holds funds. Design notes live in `PORTING.md`.

```
App / web --(POST /rpc)-----------> API Gateway --> Lambda api     --\
Pey       --(POST /pey/webhook)---> API Gateway --> Lambda webhook --+--> DynamoDB (single table)
EventBridge (crons + 1-min tick) --------------> Lambda worker  ----/        + Secrets Manager
api / webhook --(async invoke)-----------------> Lambda worker
```

| Resource | Notes |
| --- | --- |
| DynamoDB | `pk`/`sk`, `gsi1..gsiN` (N = `GSI_COUNT` from `lambdas/rc/schema.py`, partition key only, projection ALL), on-demand, PITR, TTL `ttl`. RETAIN in prod, DESTROY in dev |
| Secret | JSON `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `APNS_PRIVATE_KEY` (empty, filled by hand) and generated `PIN_PEPPER`. Retained in prod |
| Lambdas | `api` (`rc.handlers.rpc.handler`, 29 s), `webhook` (`rc.handlers.webhook.handler`, 29 s), `worker` (`rc.handlers.worker.handler`, 5 min). Logs kept 1 month |
| API Gateway | stage = `dev` / `prod`; `POST`+`OPTIONS /rpc`, `POST /pey/webhook`; throttle 50 rps / burst 100 |
| EventBridge | one rule per entry of `CRONS` in `worker.py` (input `{"cron": name}`) plus `TICK_SCHEDULE` (input `{"job":"tick"}`) |
| Web | `RentacuentaWeb` (`stacks/web_construct.py`), deployed only if `web/out` exists |

Stacks: `RentaCuenta-dev` and `RentaCuenta-prod` (context `env`). `peyMode=live` is accepted only
with `env=prod`. The phone allow-list is **not** a deploy setting: it lives in the DB table
`allowed_phones`, managed through functions.

## Context

| Key | Default | Meaning |
| --- | --- | --- |
| `env` | `dev` | `dev` or `prod` |
| `peyMode` | `fake` | `live` only with `env=prod` |
| `domainName`, `certificateArn` | none | custom domain for the web (ACM cert in us-east-1) |
| `apnsEnv` | `development` (dev) / `production` (prod) | APNs environment |
| `apnsKeyId`, `apnsTeamId` | empty | APNs token auth identifiers |
| `publicWebUrl` | empty | public web URL used in links/SMS |

## Deploy

Prerequisites: AWS CLI with credentials, Node 20+ (for `npx aws-cdk`), Python 3.12+.

```bash
cd aws
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt -r requirements-dev.txt

# 1. one-time per account/region
npx aws-cdk bootstrap aws://<ACCOUNT>/us-east-1

# 2. vendor Lambda dependencies (APNs needs them; run again when requirements-lambda.txt changes)
./scripts/vendor.sh

# 3. build the static web (creates web/out)
(cd ../web && npm ci && npx next build)

# 4. deploy dev
npx aws-cdk deploy RentaCuenta-dev
```

If `_vendor` or `web/out` are missing, `cdk synth` still works and prints warnings.

### Fill the secret

The stack creates the secret with empty values and a generated `PIN_PEPPER`. **Never overwrite
`PIN_PEPPER`** (it would invalidate every PIN hash). Read the current JSON, change only your keys,
write it back:

```bash
ARN=$(aws cloudformation describe-stacks --stack-name RentaCuenta-dev \
  --query "Stacks[0].Outputs[?OutputKey=='SecretArn'].OutputValue" --output text)
CUR=$(aws secretsmanager get-secret-value --secret-id "$ARN" --query SecretString --output text)
NEW=$(echo "$CUR" | jq --arg k "$PEY_API_KEY" --arg w "$PEY_WEBHOOK_SECRET" \
  --rawfile p AuthKey_XXXX.p8 '.PEY_API_KEY=$k | .PEY_WEBHOOK_SECRET=$w | .APNS_PRIVATE_KEY=$p')
aws secretsmanager put-secret-value --secret-id "$ARN" --secret-string "$NEW"
```

### Pey webhook

Register the `WebhookUrl` stack output (`https://<id>.execute-api.<region>.amazonaws.com/<env>/pey/webhook`)
in Pey's dashboard. The signature is verified with `PEY_WEBHOOK_SECRET`.

### Seed the demo

Seeding goes through an internal function invoked on the worker Lambda. Exact command: **TBD by integrator**.

### Prod

```bash
npx aws-cdk deploy RentaCuenta-prod -c env=prod -c peyMode=live \
  -c apnsKeyId=XXXX -c apnsTeamId=YYYY -c publicWebUrl=https://rentacuenta.com
```

Keep `peyMode=fake` for a first prod deploy until the secret and webhook are verified. Table and
secret are retained when the stack is deleted.

## Tests and synth (no AWS credentials needed)

```bash
cd aws && .venv/bin/python -m pytest tests -q
CDK_DEFAULT_ACCOUNT=123456789012 CDK_DEFAULT_REGION=us-east-1 npx aws-cdk synth -c env=dev -q
```

## Costs (rough, low traffic)

Everything is pay-per-use. Idle cost is near zero except: Secrets Manager (~$0.40/month per
secret), the 1-minute tick (~43k worker invocations/month, inside the Lambda free tier, a few cents
of DynamoDB reads), CloudWatch logs, and CloudFront/S3 (cents). DynamoDB PITR adds ~20% of storage
cost. A pilot should stay under about $2-5/month per stack. API Gateway is $3.50 per million requests.

## Custom domain: rentacuenta.com

`rentacuenta.com` currently points at Vercel, so moving DNS is **Roberto's call**; nothing here
changes it. When he decides:

1. Request an ACM certificate for `rentacuenta.com` (and `www`) in **us-east-1** (DNS validation).
2. Deploy with `-c domainName=rentacuenta.com -c certificateArn=arn:aws:acm:us-east-1:...`.
3. Point DNS at the CloudFront distribution domain (output of the web construct): an ALIAS/ANAME
   for the apex, or a CNAME for `www`. If the zone is in Route 53 the construct can manage the
   record; with an external DNS provider create it by hand.
4. Lower the TTL beforehand and keep Vercel running until the new site is verified, for rollback.

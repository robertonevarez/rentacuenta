#!/usr/bin/env bash
# Prompts (hidden) for the Pey values (Enter keeps the current one) and writes them into the prod secret. Other keys, PIN_PEPPER
# included, are kept. Nothing is printed. Then restarts the Lambdas so they read the new values.
set -euo pipefail
AWS="${AWS_BIN:-$HOME/.local/bin/aws}"
opts=(--profile rentacuenta --region us-east-2)
read -rsp "PEY_WEBHOOK_SECRET (Enter to keep): " W; echo
read -rsp "PEY_API_KEY (Enter to keep): " K; echo
[ -n "$K$W" ] || { echo "Nothing entered; nothing changed." >&2; exit 1; }
CUR=$("$AWS" "${opts[@]}" secretsmanager get-secret-value --secret-id rentacuenta/prod --query SecretString --output text)
# Values go through the environment and stdin, never the command line.
NEW=$(printf '%s' "$CUR" | K="$K" W="$W" jq -c 'if (.PIN_PEPPER // "") == "" then error("PIN_PEPPER missing") else (if env.K != "" then .PEY_API_KEY=env.K else . end) | (if env.W != "" then .PEY_WEBHOOK_SECRET=env.W else . end) end')
printf '%s' "$NEW" | "$AWS" "${opts[@]}" secretsmanager put-secret-value --secret-id rentacuenta/prod --secret-string file:///dev/stdin >/dev/null
for fn in api webhook worker; do
  "$AWS" "${opts[@]}" lambda update-function-configuration --function-name "rentacuenta-prod-$fn" \
    --description "secret updated $(date -u +%FT%TZ)" >/dev/null
done
echo "Secret saved and Lambdas restarted."

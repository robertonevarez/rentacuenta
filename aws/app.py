#!/usr/bin/env python3
"""CDK app for RentaCuenta (Convex -> AWS port).

Usage:
  cdk synth -c env=dev            # stack RentaCuenta-dev
  cdk deploy RentaCuenta-dev
  cdk deploy -c env=prod -c peyMode=live RentaCuenta-prod

Context (all optional):
  env              dev (default) | prod
  peyMode          fake (default) | live      (only prod may be live; dev is always fake)
  domainName       custom domain for the web (e.g. rentacuenta.com)
  domainAliases    comma-separated extra names (e.g. www.rentacuenta.com), redirected to domainName
  certificateArn   ACM certificate (us-east-1) covering domainName and domainAliases
  apnsEnv          APNs environment (default: development on dev, production on prod)
  apnsKeyId, apnsTeamId, publicWebUrl
  The phone allow-list lives in the DB table allowed_phones, managed through functions.
  Any key can be set per environment as "<env>:<key>" (e.g. "dev:domainName" in cdk.json); that
  wins over the plain key, so a plain `cdk deploy RentaCuenta-dev` keeps the dev domain.

Every resource is tagged Project=rentacuenta, Environment=<env>, ManagedBy=cdk, Repo=...
"""
import os

import aws_cdk as cdk

from stacks.rentacuenta_stack import RentaCuentaStack

HERE = os.path.dirname(os.path.abspath(__file__))

app = cdk.App()


def raw_ctx(name: str, default: str = "") -> str:
    value = app.node.try_get_context(name)
    return default if value is None else str(value)


app_env = raw_ctx("env", "dev")


def ctx(name: str, default: str = "") -> str:
    """The per-environment value ("dev:domainName") if set, else the plain key."""
    value = app.node.try_get_context(f"{app_env}:{name}")
    return raw_ctx(name, default) if value is None else str(value)


if app_env not in ("dev", "prod"):
    raise ValueError("context env must be 'dev' or 'prod'")

pey_mode = ctx("peyMode", "fake")
if pey_mode not in ("fake", "live"):
    raise ValueError("context peyMode must be 'fake' or 'live'")
if pey_mode == "live" and app_env != "prod":
    raise ValueError("peyMode=live is only allowed with env=prod")

RentaCuentaStack(
    app,
    f"RentaCuenta-{app_env}",
    app_env=app_env,
    pey_mode=pey_mode,
    domain_name=ctx("domainName") or None,
    domain_aliases=[a.strip() for a in ctx("domainAliases").split(",") if a.strip()],
    certificate_arn=ctx("certificateArn") or None,
    apns_env=ctx("apnsEnv") or None,
    apns_key_id=ctx("apnsKeyId"),
    apns_team_id=ctx("apnsTeamId"),
    public_web_url=ctx("publicWebUrl"),
    repo_root=os.path.dirname(HERE),
    env=cdk.Environment(
        account=os.environ.get("CDK_DEFAULT_ACCOUNT"),
        region=os.environ.get("CDK_DEFAULT_REGION") or "us-east-1",
    ),
)

for key, value in (
    ("Project", "rentacuenta"),
    ("Environment", app_env),
    ("ManagedBy", "cdk"),
    ("Repo", "robertonevarez/rentacuenta"),
):
    cdk.Tags.of(app).add(key, value)

app.synth()

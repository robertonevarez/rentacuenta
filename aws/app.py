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
  certificateArn   ACM certificate (us-east-1) for domainName
  apnsEnv          APNs environment (default: development on dev, production on prod)
  apnsKeyId, apnsTeamId, publicWebUrl
  The phone allow-list lives in the DB table allowed_phones, managed through functions.
"""
import os

import aws_cdk as cdk

from stacks.rentacuenta_stack import RentaCuentaStack

HERE = os.path.dirname(os.path.abspath(__file__))

app = cdk.App()


def ctx(name: str, default: str = "") -> str:
    value = app.node.try_get_context(name)
    return default if value is None else str(value)


app_env = ctx("env", "dev")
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

app.synth()

import json
import os
import re
import sys

import aws_cdk as cdk
import pytest
from aws_cdk.assertions import Annotations, Match, Template

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from stacks.rentacuenta_stack import CRONS, GSI_COUNT, RentaCuentaStack  # noqa: E402

ENV = cdk.Environment(account="123456789012", region="us-east-1")


def build_stack(app_env="dev", pey_mode="fake", repo_root=None, **kw):
    app = cdk.App()
    stack = RentaCuentaStack(
        app, f"RentaCuenta-{app_env}", app_env=app_env, pey_mode=pey_mode, repo_root=repo_root, env=ENV, **kw
    )
    return stack


@pytest.fixture(scope="module")
def empty_root(tmp_path_factory):
    return str(tmp_path_factory.mktemp("root"))


@pytest.fixture(scope="module")
def dev(empty_root):
    return Template.from_stack(build_stack("dev", repo_root=empty_root))


@pytest.fixture(scope="module")
def prod(empty_root):
    return Template.from_stack(
        build_stack("prod", "live", repo_root=empty_root, apns_key_id="KEY1", apns_team_id="TEAM1",
                    public_web_url="https://rentacuenta.com")
    )


def fn_by_handler(t, handler):
    fns = t.find_resources("AWS::Lambda::Function", {"Properties": {"Handler": handler}})
    assert len(fns) == 1
    return next(iter(fns.items()))


def test_table(dev, prod):
    dev.has_resource_properties("AWS::DynamoDB::Table", {
        "BillingMode": "PAY_PER_REQUEST",
        "KeySchema": [{"AttributeName": "pk", "KeyType": "HASH"}, {"AttributeName": "sk", "KeyType": "RANGE"}],
        "TimeToLiveSpecification": {"AttributeName": "ttl", "Enabled": True},
        "PointInTimeRecoverySpecification": {"PointInTimeRecoveryEnabled": True},
    })
    for t, policy in ((dev, "Delete"), (prod, "Retain")):
        tables = t.find_resources("AWS::DynamoDB::Table")
        assert len(tables) == 1
        assert next(iter(tables.values()))["DeletionPolicy"] == policy


def test_gsis(dev):
    table = next(iter(dev.find_resources("AWS::DynamoDB::Table").values()))["Properties"]
    gsis = table["GlobalSecondaryIndexes"]
    assert GSI_COUNT >= 1 and len(gsis) == GSI_COUNT
    for n, g in enumerate(sorted(gsis, key=lambda g: g["IndexName"]), 1):
        assert g["KeySchema"] == [{"AttributeName": f"gsi{n}pk", "KeyType": "HASH"}]
        assert g["Projection"] == {"ProjectionType": "ALL"}
    assert {g["IndexName"] for g in gsis} == {f"gsi{n}" for n in range(1, GSI_COUNT + 1)}


def test_secret(dev, prod):
    dev.has_resource_properties("AWS::SecretsManager::Secret", {
        "GenerateSecretString": Match.object_like({
            "GenerateStringKey": "PIN_PEPPER",
            "SecretStringTemplate": json.dumps({"PEY_API_KEY": "", "PEY_WEBHOOK_SECRET": "", "APNS_PRIVATE_KEY": ""}),
        })
    })
    assert next(iter(prod.find_resources("AWS::SecretsManager::Secret").values()))["DeletionPolicy"] == "Retain"
    assert next(iter(dev.find_resources("AWS::SecretsManager::Secret").values()))["DeletionPolicy"] == "Delete"


def test_lambdas(dev):
    dev.resource_count_is("AWS::Lambda::Function", 3)
    for handler, timeout in (("rc.handlers.rpc.handler", 29), ("rc.handlers.webhook.handler", 29),
                             ("rc.handlers.worker.handler", 300)):
        _, fn = fn_by_handler(dev, handler)
        p = fn["Properties"]
        assert p["Runtime"] == "python3.12" and p["Architectures"] == ["arm64"] and p["Timeout"] == timeout
        env = p["Environment"]["Variables"]
        for k in ("TABLE_NAME", "SECRET_ARN", "APP_ENV", "PEY_MODE", "PEY_ONE_CENTAVO_ONLY",
                  "PEY_PUSH_EXPIRATION_SECONDS", "APNS_BUNDLE_ID", "APNS_ENV"):
            assert k in env
        assert env["APP_ENV"] == "dev" and env["PEY_MODE"] == "fake" and env["SMS_MODE"] == "static"
        assert ("WORKER_FUNCTION_NAME" in env) == (handler != "rc.handlers.worker.handler")
    dev.resource_count_is("AWS::Logs::LogGroup", 3)
    dev.has_resource_properties("AWS::Logs::LogGroup", {"RetentionInDays": 30})


def test_prod_env(prod):
    _, fn = fn_by_handler(prod, "rc.handlers.rpc.handler")
    env = fn["Properties"]["Environment"]["Variables"]
    assert env["PEY_MODE"] == "live" and env["APP_ENV"] == "prod" and env["SMS_MODE"] == "invite"
    assert env["APNS_KEY_ID"] == "KEY1" and env["PUBLIC_WEB_URL"] == "https://rentacuenta.com"


def test_live_requires_prod(empty_root):
    with pytest.raises(ValueError):
        build_stack("dev", "live", repo_root=empty_root)


def test_iam_least_privilege(dev):
    for pol in dev.find_resources("AWS::IAM::Policy").values():
        for st in pol["Properties"]["PolicyDocument"]["Statement"]:
            actions = st["Action"] if isinstance(st["Action"], list) else [st["Action"]]
            assert not any(a == "*" or a.endswith(":*") for a in actions), actions
    # invoke permission only on the worker, only for api + webhook
    invokes = [
        (name, st) for name, pol in dev.find_resources("AWS::IAM::Policy").items()
        for st in pol["Properties"]["PolicyDocument"]["Statement"]
        if st["Action"] == "lambda:InvokeFunction"
    ]
    assert len(invokes) == 2
    worker_id, _ = fn_by_handler(dev, "rc.handlers.worker.handler")
    for _, st in invokes:
        assert json.dumps(st["Resource"]).count(worker_id) >= 1
    # secret read only, no write
    dev.has_resource_properties("AWS::IAM::Policy", {"PolicyDocument": {"Statement": Match.array_with([
        Match.object_like({"Action": ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]})
    ])}})


def test_schedules(dev):
    rules = dev.find_resources("AWS::Events::Rule")
    assert len(rules) == len(CRONS) + 1
    inputs = []
    for r in rules.values():
        inputs.append(json.loads(r["Properties"]["Targets"][0]["Input"]))
    for name in CRONS:
        assert {"cron": name} in inputs
    assert {"job": "tick"} in inputs


def test_api(dev, prod):
    dev.has_resource_properties("AWS::ApiGateway::Stage", {
        "StageName": "dev",
        "MethodSettings": [Match.object_like({"ThrottlingRateLimit": 50, "ThrottlingBurstLimit": 100})],
    })
    prod.has_resource_properties("AWS::ApiGateway::Stage", {"StageName": "prod"})
    dev.has_resource_properties("AWS::ApiGateway::Resource", {"PathPart": "rpc"})
    dev.has_resource_properties("AWS::ApiGateway::Method", {"HttpMethod": "POST", "AuthorizationType": "NONE"})
    dev.has_resource_properties("AWS::ApiGateway::Method", {"HttpMethod": "OPTIONS"})
    methods = dev.find_resources("AWS::ApiGateway::Method")
    assert sorted(m["Properties"]["HttpMethod"] for m in methods.values()) == ["OPTIONS", "POST", "POST"]
    for out in ("ApiUrl", "RpcUrl", "WebhookUrl", "TableName", "SecretArn"):
        assert out in dev.to_json()["Outputs"]


def test_warnings_without_web(empty_root):
    stack = build_stack("dev", repo_root=empty_root)
    warnings = Annotations.from_stack(stack).find_warning("*", Match.string_like_regexp("Web not deployed"))
    assert len(warnings) == 1


def test_readable_names(dev, prod):
    for t, env in ((dev, "dev"), (prod, "prod")):
        t.has_resource_properties("AWS::DynamoDB::Table", {"TableName": f"rentacuenta-{env}"})
        t.has_resource_properties("AWS::SecretsManager::Secret", {"Name": f"rentacuenta/{env}"})
        t.has_resource_properties("AWS::ApiGateway::RestApi", {"Name": f"rentacuenta-{env}"})
        for short in ("api", "webhook", "worker"):
            t.has_resource_properties("AWS::Lambda::Function", {"FunctionName": f"rentacuenta-{env}-{short}"})
            t.has_resource_properties("AWS::Logs::LogGroup", {"LogGroupName": f"/aws/lambda/rentacuenta-{env}-{short}"})
    assert "WorkerFunctionName" in dev.to_json()["Outputs"]


def test_resource_group(dev, prod):
    for t, env in ((dev, "dev"), (prod, "prod")):
        t.resource_count_is("AWS::ServiceCatalogAppRegistry::Application", 0)  # denied by the project SCP
        group = next(iter(t.find_resources("AWS::ResourceGroups::Group").values()))["Properties"]
        assert re.fullmatch(r"[\sa-zA-Z0-9_\.-]*", group["Description"])
        t.has_resource_properties("AWS::ResourceGroups::Group", {
            "Name": f"rentacuenta-{env}",
            "ResourceQuery": {"Type": "TAG_FILTERS_1_0", "Query": Match.object_like({"TagFilters": [
                {"Key": "Project", "Values": ["rentacuenta"]}, {"Key": "Environment", "Values": [env]},
            ]})},
        })

"""RentaCuenta: DynamoDB + Secrets Manager + 3 Python Lambdas + API Gateway + EventBridge (+ web)."""
import ast
import json
import os
import sys

import aws_cdk as cdk
from aws_cdk import (
    Annotations,
    Duration,
    RemovalPolicy,
    Stack,
    aws_apigateway as apigw,
    aws_dynamodb as dynamodb,
    aws_events as events,
    aws_events_targets as targets,
    aws_lambda as _lambda,
    aws_logs as logs,
    aws_secretsmanager as secretsmanager,
    aws_resourcegroups as resourcegroups,
)
from constructs import Construct

AWS_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LAMBDAS_DIR = os.path.join(AWS_DIR, "lambdas")

# rc/schema.py has no imports, so it is safe to import here.
if LAMBDAS_DIR not in sys.path:
    sys.path.insert(0, LAMBDAS_DIR)
from rc.schema import GSI_COUNT  # noqa: E402


def _read_worker_constants() -> tuple:
    """Parse CRONS / TICK_SCHEDULE out of worker.py without importing it (it pulls in the runtime)."""
    path = os.path.join(LAMBDAS_DIR, "rc", "handlers", "worker.py")
    values = {}
    with open(path, encoding="utf-8") as f:
        for node in ast.parse(f.read()).body:
            if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
                if node.targets[0].id in ("CRONS", "TICK_SCHEDULE"):
                    values[node.targets[0].id] = ast.literal_eval(node.value)
    return values["CRONS"], values["TICK_SCHEDULE"]


CRONS, TICK_SCHEDULE = _read_worker_constants()


def _schedule(expr: str) -> events.Schedule:
    return events.Schedule.expression(expr)


class RentaCuentaStack(Stack):
    def __init__(
        self,
        scope: Construct,
        construct_id: str,
        *,
        app_env: str,
        pey_mode: str = "fake",
        domain_name: str = None,
        domain_aliases: list = None,
        certificate_arn: str = None,
        apns_env: str = None,
        apns_key_id: str = "",
        apns_team_id: str = "",
        public_web_url: str = "",
        repo_root: str = None,
        lambda_path: str = LAMBDAS_DIR,
        **kwargs,
    ) -> None:
        super().__init__(scope, construct_id, **kwargs)
        is_prod = app_env == "prod"
        if pey_mode == "live" and not is_prod:
            raise ValueError("live Pey mode is only allowed in prod")
        removal = RemovalPolicy.RETAIN if is_prod else RemovalPolicy.DESTROY
        repo_root = repo_root or os.path.dirname(AWS_DIR)
        apns_env = apns_env or ("production" if is_prod else "development")
        prefix = f"rentacuenta-{app_env}"  # readable physical names: rentacuenta-dev-api, ...

        # ---- Grouping: a tag-based resource group per env. (myApplications/AppRegistry is denied by the
        # project's service control policy, and AppRegistry is in maintenance mode anyway.)
        resourcegroups.CfnGroup(
            self,
            "ResourceGroup",
            name=prefix,
            description=f"RentaCuenta {app_env} - resources tagged Project rentacuenta and Environment {app_env}",
            resource_query=resourcegroups.CfnGroup.ResourceQueryProperty(
                type="TAG_FILTERS_1_0",
                query=resourcegroups.CfnGroup.QueryProperty(
                    resource_type_filters=["AWS::AllSupported"],
                    tag_filters=[
                        resourcegroups.CfnGroup.TagFilterProperty(key="Project", values=["rentacuenta"]),
                        resourcegroups.CfnGroup.TagFilterProperty(key="Environment", values=[app_env]),
                    ],
                ),
            ),
        )

        # ---- DynamoDB (single table) ----
        table = dynamodb.Table(
            self,
            "Table",
            table_name=prefix,
            partition_key=dynamodb.Attribute(name="pk", type=dynamodb.AttributeType.STRING),
            sort_key=dynamodb.Attribute(name="sk", type=dynamodb.AttributeType.STRING),
            billing_mode=dynamodb.BillingMode.PAY_PER_REQUEST,
            time_to_live_attribute="ttl",
            point_in_time_recovery_specification=dynamodb.PointInTimeRecoverySpecification(
                point_in_time_recovery_enabled=True
            ),
            removal_policy=removal,
        )
        for n in range(1, GSI_COUNT + 1):
            table.add_global_secondary_index(
                index_name=f"gsi{n}",
                partition_key=dynamodb.Attribute(name=f"gsi{n}pk", type=dynamodb.AttributeType.STRING),
                projection_type=dynamodb.ProjectionType.ALL,
            )

        # ---- Secret: PIN_PEPPER generated; the rest filled by hand after deploy ----
        secret = secretsmanager.Secret(
            self,
            "AppSecret",
            secret_name=f"rentacuenta/{app_env}",
            description=f"RentaCuenta {app_env}: PEY_API_KEY, PEY_WEBHOOK_SECRET, APNS_PRIVATE_KEY, PIN_PEPPER",
            generate_secret_string=secretsmanager.SecretStringGenerator(
                secret_string_template=json.dumps(
                    {"PEY_API_KEY": "", "PEY_WEBHOOK_SECRET": "", "APNS_PRIVATE_KEY": ""}
                ),
                generate_string_key="PIN_PEPPER",
                exclude_punctuation=True,
                password_length=48,
            ),
            removal_policy=removal,
        )

        # ---- Lambdas ----
        # API_BASE_URL is left empty: referencing the RestApi URL from a function the API integrates
        # with would create a dependency cycle. The URL is the ApiUrl output.
        common_env = {
            "TABLE_NAME": table.table_name,
            "SECRET_ARN": secret.secret_arn,
            "APP_ENV": app_env,
            "PEY_MODE": pey_mode,
            "PEY_ONE_CENTAVO_ONLY": "true",
            "PEY_PUSH_EXPIRATION_SECONDS": "600",
            "PUBLIC_WEB_URL": public_web_url,
            "APNS_ENV": apns_env,
            "APNS_BUNDLE_ID": "com.rentacuenta.app",
            "APNS_KEY_ID": apns_key_id,
            "APNS_TEAM_ID": apns_team_id,
            "API_BASE_URL": "",
        }
        if is_prod:
            common_env["SMS_MODE"] = "invite"
        else:
            common_env["SMS_MODE"] = "static"
            common_env["FAKE_PEY_AUTOPAY_SECONDS"] = "15"

        code = _lambda.Code.from_asset(
            lambda_path,
            exclude=["tests", "**/tests", "**/tests/*", "__pycache__", "**/__pycache__", ".pytest_cache", "**/.pytest_cache", "*.pyc", ".gitignore"],
        )

        def make_fn(name: str, short: str, handler: str, timeout: int, memory: int) -> _lambda.Function:
            function_name = f"{prefix}-{short}"
            fn = _lambda.Function(
                self,
                name,
                function_name=function_name,
                runtime=_lambda.Runtime.PYTHON_3_12,
                architecture=_lambda.Architecture.ARM_64,
                handler=handler,
                code=code,
                memory_size=memory,
                timeout=Duration.seconds(timeout),
                environment=dict(common_env),
                log_group=logs.LogGroup(
                    self,
                    f"{name}Logs",
                    log_group_name=f"/aws/lambda/{function_name}",
                    retention=logs.RetentionDays.ONE_MONTH,
                    removal_policy=RemovalPolicy.DESTROY,
                ),
            )
            table.grant_read_write_data(fn)
            secret.grant_read(fn)
            return fn

        worker_fn = make_fn("WorkerFunction", "worker", "rc.handlers.worker.handler", 300, 512)
        api_fn = make_fn("ApiFunction", "api", "rc.handlers.rpc.handler", 29, 512)
        webhook_fn = make_fn("WebhookFunction", "webhook", "rc.handlers.webhook.handler", 29, 256)
        for fn in (api_fn, webhook_fn):
            fn.add_environment("WORKER_FUNCTION_NAME", worker_fn.function_name)
            worker_fn.grant_invoke(fn)

        # ---- API Gateway ----
        api = apigw.RestApi(
            self,
            "Api",
            rest_api_name=f"rentacuenta-{app_env}",
            # The CloudWatch role is one setting per account and region; dev owns it, prod must not replace it.
            cloud_watch_role=not is_prod,
            description=f"RentaCuenta {app_env} API",
            deploy_options=apigw.StageOptions(
                stage_name=app_env,
                throttling_rate_limit=50,
                throttling_burst_limit=100,
            ),
        )
        rpc = api.root.add_resource("rpc")
        rpc.add_method("POST", apigw.LambdaIntegration(api_fn))
        rpc.add_method("OPTIONS", apigw.LambdaIntegration(api_fn))
        api.root.add_resource("pey").add_resource("webhook").add_method("POST", apigw.LambdaIntegration(webhook_fn))

        # ---- EventBridge ----
        for name, expr in CRONS.items():
            rule_id = "Cron" + "".join(p.capitalize() for p in name.replace(":", "_").split("_"))
            events.Rule(
                self,
                rule_id,
                description=f"Cron {name}",
                schedule=_schedule(expr),
                targets=[targets.LambdaFunction(worker_fn, event=events.RuleTargetInput.from_object({"cron": name}))],
            )
        events.Rule(
            self,
            "TickRule",
            description="Scheduler tick: runs due scheduled jobs",
            schedule=_schedule(TICK_SCHEDULE),
            targets=[targets.LambdaFunction(worker_fn, event=events.RuleTargetInput.from_object({"job": "tick"}))],
        )

        # ---- Outputs ----
        cdk.CfnOutput(self, "ApiUrl", value=api.url)
        cdk.CfnOutput(self, "RpcUrl", value=f"{api.url}rpc")
        cdk.CfnOutput(self, "WebhookUrl", value=f"{api.url}pey/webhook", description="Register in Pey")
        cdk.CfnOutput(self, "TableName", value=table.table_name)
        cdk.CfnOutput(self, "SecretArn", value=secret.secret_arn)
        cdk.CfnOutput(self, "WorkerFunctionName", value=worker_fn.function_name)
        cdk.CfnOutput(self, "ResourceGroupName", value=prefix, description="Resource Groups console")

        # ---- Build checks ----
        if os.path.exists(os.path.join(AWS_DIR, "requirements-lambda.txt")) and not os.path.isdir(
            os.path.join(lambda_path, "_vendor")
        ):
            Annotations.of(self).add_warning(
                "aws/lambdas/_vendor is missing: run aws/scripts/vendor.sh before deploying (APNs needs it)."
            )

        # ---- Web (S3 + CloudFront), only when the construct and the build output exist ----
        site_dir = os.path.join(repo_root, "web", "out")
        has_construct = os.path.exists(os.path.join(AWS_DIR, "stacks", "web_construct.py"))
        if has_construct and os.path.isdir(site_dir):
            from stacks.web_construct import RentacuentaWeb

            RentacuentaWeb(
                self,
                "Web",
                api=api,
                site_dir=site_dir,
                domain_name=domain_name,
                domain_aliases=domain_aliases,
                certificate_arn=certificate_arn,
            )
        else:
            Annotations.of(self).add_warning(
                "Web not deployed: needs aws/stacks/web_construct.py and web/out "
                "(cd web && npm ci && npx next build)."
            )

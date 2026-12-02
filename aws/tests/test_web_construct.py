import json
import os
import shutil
import subprocess
import sys

import aws_cdk as cdk
import pytest
from aws_cdk import aws_apigateway as apigw
from aws_cdk.assertions import Match, Template

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from stacks.web_construct import (  # noqa: E402
    API_STRIP_FUNCTION_CODE,
    REWRITE_FUNCTION_CODE,
    RentacuentaWeb,
    rewrite_function_code,
)

ENV = cdk.Environment(account="123456789012", region="us-east-1")


@pytest.fixture(scope="module")
def site_dir(tmp_path_factory):
    d = tmp_path_factory.mktemp("out")
    (d / "index.html").write_text("<html></html>")
    return str(d)


def build(site_dir, **kw):
    app = cdk.App()
    stack = cdk.Stack(app, "WebTest", env=ENV)
    api = apigw.RestApi(stack, "Api", deploy_options=apigw.StageOptions(stage_name="prod"))
    api.root.add_method("GET")
    RentacuentaWeb(stack, "Web", api=api, site_dir=site_dir, **kw)
    return Template.from_stack(stack)


@pytest.fixture(scope="module")
def template(site_dir):
    return build(site_dir)


def distribution_config(template):
    (dist,) = template.find_resources("AWS::CloudFront::Distribution").values()
    return dist["Properties"]["DistributionConfig"]


def test_private_bucket_behind_origin_access_control(template):
    template.has_resource_properties(
        "AWS::S3::Bucket",
        {"PublicAccessBlockConfiguration": {
            "BlockPublicAcls": True, "BlockPublicPolicy": True,
            "IgnorePublicAcls": True, "RestrictPublicBuckets": True}},
    )
    template.resource_count_is("AWS::CloudFront::OriginAccessControl", 1)
    template.has_resource_properties(
        "AWS::S3::BucketPolicy",
        {"PolicyDocument": {"Statement": Match.array_with([
            Match.object_like({"Principal": {"Service": "cloudfront.amazonaws.com"}, "Action": "s3:GetObject"})
        ])}},
    )


def test_distribution_root_and_missing_page(template):
    config = distribution_config(template)
    assert config["DefaultRootObject"] == "index.html"
    assert config["CustomErrorResponses"] == [
        {"ErrorCode": 403, "ResponseCode": 404, "ResponsePagePath": "/404.html", "ErrorCachingMinTTL": 10}
    ]
    assert "Aliases" not in config


def test_api_behaviour_reaches_the_stage_without_caching(template):
    config = distribution_config(template)
    behaviour = next(b for b in config["CacheBehaviors"] if b["PathPattern"] == "/api/*")
    assert sorted(behaviour["AllowedMethods"]) == ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    assert behaviour["ViewerProtocolPolicy"] == "https-only"
    # Managed policies: CachingDisabled and AllViewerExceptHostHeader.
    assert behaviour["CachePolicyId"] == "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
    assert behaviour["OriginRequestPolicyId"] == "b689b0a8-53d0-40ab-baf2-68738e2966ac"
    assert len(behaviour["FunctionAssociations"]) == 1
    origin = next(o for o in config["Origins"] if o["Id"] == behaviour["TargetOriginId"])
    # "/" + the stage name taken from the API url at deploy time.
    assert json.dumps(origin["OriginPath"]).startswith('{"Fn::Join": ["", ["/"')
    assert "execute-api" in json.dumps(origin["DomainName"])


def test_token_routes_use_the_private_headers_policy(template):
    config = distribution_config(template)
    patterns = {b["PathPattern"]: b for b in config["CacheBehaviors"]}
    assert {"/t/*", "/r/*", "/i/*", "/api/*"} == set(patterns)
    private_ids = {patterns[p]["ResponseHeadersPolicyId"] and json.dumps(patterns[p]["ResponseHeadersPolicyId"])
                   for p in ("/t/*", "/r/*", "/i/*")}
    assert len(private_ids) == 1
    assert json.dumps(config["DefaultCacheBehavior"]["ResponseHeadersPolicyId"]) not in private_ids

    template.has_resource_properties(
        "AWS::CloudFront::ResponseHeadersPolicy",
        {"ResponseHeadersPolicyConfig": Match.object_like({
            "SecurityHeadersConfig": Match.object_like({
                "ReferrerPolicy": {"ReferrerPolicy": "no-referrer", "Override": True}}),
            "CustomHeadersConfig": {"Items": Match.array_with([
                {"Header": "X-Robots-Tag", "Value": "noindex, nofollow", "Override": True},
                {"Header": "Cache-Control", "Value": "private, no-store", "Override": True},
            ])},
        })},
    )
    template.has_resource_properties(
        "AWS::CloudFront::ResponseHeadersPolicy",
        {"ResponseHeadersPolicyConfig": Match.object_like({
            "SecurityHeadersConfig": Match.object_like({
                "ContentTypeOptions": {"Override": True},
                "FrameOptions": {"FrameOption": "DENY", "Override": True},
                "ReferrerPolicy": {"ReferrerPolicy": "strict-origin-when-cross-origin", "Override": True}}),
            "CustomHeadersConfig": {"Items": [
                {"Header": "Permissions-Policy", "Value": "camera=(), microphone=(), geolocation=()",
                 "Override": True}]},
        })},
    )


def test_two_cloudfront_functions_and_site_deployments(template):
    template.resource_count_is("AWS::CloudFront::Function", 2)
    template.has_resource_properties("AWS::CloudFront::Function", {
        "FunctionConfig": {"Runtime": "cloudfront-js-2.0", "Comment": Match.any_value()},
        "FunctionCode": REWRITE_FUNCTION_CODE,
    })
    template.resource_count_is("Custom::CDKBucketDeployment", 2)
    template.has_resource_properties("Custom::CDKBucketDeployment", {
        "DistributionPaths": ["/*"], "Prune": True, "Exclude": ["*/opengraph-image", "opengraph-image"],
    })
    template.has_resource_properties("Custom::CDKBucketDeployment", {
        "SystemMetadata": Match.object_like({"content-type": "image/png"}), "Prune": False,
    })


def test_outputs(template):
    outputs = template.to_json()["Outputs"]
    assert "SiteUrl" in "".join(outputs)
    assert "DistributionDomain" in "".join(outputs)


def test_custom_domain_needs_both_domain_and_certificate(site_dir):
    cert = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
    template = build(site_dir, domain_name="rentacuenta.com", certificate_arn=cert)
    config = distribution_config(template)
    assert config["Aliases"] == ["rentacuenta.com"]
    assert config["ViewerCertificate"]["AcmCertificateArn"] == cert
    with pytest.raises(ValueError):
        build(site_dir, domain_name="rentacuenta.com")


def test_domain_aliases(site_dir):
    cert = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
    template = build(site_dir, domain_name="rentacuenta.com", domain_aliases=["www.rentacuenta.com"],
                     certificate_arn=cert)
    assert distribution_config(template)["Aliases"] == ["rentacuenta.com", "www.rentacuenta.com"]
    template.has_resource_properties("AWS::CloudFront::Function", {
        "FunctionCode": rewrite_function_code("rentacuenta.com"),
    })
    with pytest.raises(ValueError):
        build(site_dir, domain_aliases=["www.rentacuenta.com"])


# The CloudFront Function code, run for real.
node = shutil.which("node")


def run_handler(code, uri):
    script = code + "\nvar out = handler({request: {uri: process.argv[1]}}); console.log(out.uri);"
    return subprocess.run([node, "-e", script, uri], capture_output=True, text=True, check=True).stdout.strip()


@pytest.mark.skipif(node is None, reason="node is not installed")
@pytest.mark.parametrize("uri,expected", [
    ("/", "/index.html"),
    ("/privacidad", "/privacidad/index.html"),
    ("/privacidad/", "/privacidad/index.html"),
    ("/t/AbC_-123456789012345678", "/t/index.html"),
    ("/t/AbC_-123456789012345678/", "/t/index.html"),
    ("/r/AbC_-123456789012345678", "/r/index.html"),
    ("/i/AbC_-123456789012345678/", "/i/index.html"),
    ("/r/ejemplo", "/r/ejemplo/index.html"),
    ("/r/ejemplo/", "/r/ejemplo/index.html"),
    ("/r/ejemplo/opengraph-image", "/r/ejemplo/opengraph-image"),
    ("/r/opengraph-image", "/r/opengraph-image"),
    ("/opengraph-image", "/opengraph-image"),
    ("/_next/static/chunks/app.js", "/_next/static/chunks/app.js"),
    ("/icon.png", "/icon.png"),
    ("/t/index.txt", "/t/index.txt"),
])
def test_rewrite_function(uri, expected):
    assert run_handler(REWRITE_FUNCTION_CODE, uri) == expected


@pytest.mark.skipif(node is None, reason="node is not installed")
def test_canonical_redirect():
    code = rewrite_function_code("rentacuenta.com")

    def run(host, uri, querystring):
        script = code + (
            "\nvar ev = {request: {uri: process.argv[1], headers: {host: {value: process.argv[2]}},"
            " querystring: JSON.parse(process.argv[3])}};"
            "\nconsole.log(JSON.stringify(handler(ev)));"
        )
        out = subprocess.run([node, "-e", script, uri, host, json.dumps(querystring)],
                             capture_output=True, text=True, check=True).stdout
        return json.loads(out)

    out = run("www.rentacuenta.com", "/r/ejemplo/", {"a": {"value": "1"}, "b": {"value": ""}})
    assert out["statusCode"] == 301
    assert out["headers"]["location"]["value"] == "https://rentacuenta.com/r/ejemplo/?a=1&b"
    assert run("d123.cloudfront.net", "/", {})["headers"]["location"]["value"] == "https://rentacuenta.com/"
    assert run("rentacuenta.com", "/privacidad", {})["uri"] == "/privacidad/index.html"
    assert rewrite_function_code(None) == REWRITE_FUNCTION_CODE


@pytest.mark.skipif(node is None, reason="node is not installed")
@pytest.mark.parametrize("uri,expected", [
    ("/api/rpc", "/rpc"),
    ("/api/pey/webhook", "/pey/webhook"),
    ("/api", "/"),
    ("/apix/rpc", "/apix/rpc"),
])
def test_api_strip_function(uri, expected):
    assert run_handler(API_STRIP_FUNCTION_CODE, uri) == expected

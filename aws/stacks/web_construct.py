"""The website: a private S3 bucket + CloudFront serving the static Next.js export (web/out).

* `/api/*` goes to API Gateway, so the site calls `POST /api/rpc` same-origin (no CORS, one domain).
  A CloudFront Function strips the `/api` prefix; the origin path adds the stage (`/prod`), so
  `/api/rpc` reaches `{stage}/rpc` and `/api/pey/webhook` reaches `{stage}/pey/webhook`. No caching.
* `/t/<token>`, `/r/<token>`, `/i/<token>` can't be pre-rendered per token, so a viewer-request
  CloudFront Function serves the one client-rendered shell of the route (`/t/index.html`, ...) and
  the browser reads the token from the address bar. `/r/ejemplo` is a real page and is left alone.
* Security headers live in two response headers policies (a static export has no server to set
  them): the base set for everything, and the private no-referrer / noindex / no-store set for the
  token routes. Same values as web/lib/security-headers.ts.
"""
from typing import Optional

from aws_cdk import (
    CfnOutput,
    Duration,
    RemovalPolicy,
    aws_apigateway as apigateway,
    aws_certificatemanager as acm,
    aws_cloudfront as cloudfront,
    aws_cloudfront_origins as origins,
    aws_s3 as s3,
    aws_s3_deployment as s3deploy,
)
from constructs import Construct

TOKEN_ROUTES = ("t", "r", "i")

# Viewer request, S3 behaviours. Static export with trailingSlash: every page is <dir>/index.html.
REWRITE_FUNCTION_CODE = """\
function handler(event) {
  var request = event.request;
  var uri = request.uri;
  var token = uri.match(/^\\/(t|r|i)\\/([A-Za-z0-9_-]+)\\/?$/);
  if (token && token[2] !== 'ejemplo' && token[2] !== 'opengraph-image') {
    request.uri = '/' + token[1] + '/index.html';
    return request;
  }
  var last = uri.substring(uri.lastIndexOf('/') + 1);
  if (last === '') {
    request.uri = uri + 'index.html';
  } else if (last.indexOf('.') === -1 && last !== 'opengraph-image') {
    // Next writes the link-preview images without an extension.
    request.uri = uri + '/index.html';
  }
  return request;
}
"""

# Prepended to the rewrite when the site has a canonical domain: any other host (www, the
# cloudfront.net name) gets a 301 to the canonical one, keeping the path and query string.
CANONICAL_REDIRECT_CODE = """\
  var host = request.headers.host ? request.headers.host.value : '';
  if (host && host !== '__CANONICAL__') {
    var qs = Object.keys(request.querystring).map(function (k) {
      var q = request.querystring[k];
      return q.value === '' ? k : k + '=' + q.value;
    }).join('&');
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: { location: { value: 'https://__CANONICAL__' + request.uri + (qs ? '?' + qs : '') } },
    };
  }
"""


def rewrite_function_code(canonical_domain: Optional[str] = None) -> str:
    """REWRITE_FUNCTION_CODE, with the redirect to the canonical domain when there is one."""
    if not canonical_domain:
        return REWRITE_FUNCTION_CODE
    marker = "  var uri = request.uri;\n"
    redirect = CANONICAL_REDIRECT_CODE.replace("__CANONICAL__", canonical_domain)
    return REWRITE_FUNCTION_CODE.replace(marker, redirect + marker, 1)


# Viewer request, /api/* behaviour: the origin path (/{stage}) is prepended by CloudFront.
API_STRIP_FUNCTION_CODE = """\
function handler(event) {
  var request = event.request;
  if (request.uri === '/api' || request.uri.indexOf('/api/') === 0) {
    request.uri = request.uri.substring(4) || '/';
  }
  return request;
}
"""

# Same values as web/lib/security-headers.ts.
PERMISSIONS_POLICY = "camera=(), microphone=(), geolocation=()"
PRIVATE_CACHE_CONTROL = "private, no-store"
PRIVATE_ROBOTS = "noindex, nofollow"


class RentacuentaWeb(Construct):
    def __init__(
        self,
        scope: Construct,
        construct_id: str,
        *,
        api: apigateway.RestApi,
        site_dir: str,
        domain_name: Optional[str] = None,
        domain_aliases: Optional[list] = None,
        certificate_arn: Optional[str] = None,
    ) -> None:
        super().__init__(scope, construct_id)
        if bool(domain_name) != bool(certificate_arn):
            raise ValueError("domain_name and certificate_arn go together (the certificate must be in us-east-1)")
        domain_aliases = list(domain_aliases or [])
        if domain_aliases and not domain_name:
            raise ValueError("domain_aliases need domain_name")

        self.bucket = s3.Bucket(
            self,
            "SiteBucket",
            block_public_access=s3.BlockPublicAccess.BLOCK_ALL,
            encryption=s3.BucketEncryption.S3_MANAGED,
            enforce_ssl=True,
            removal_policy=RemovalPolicy.DESTROY,
            auto_delete_objects=True,
        )

        base_headers = cloudfront.ResponseHeadersPolicy(
            self,
            "BaseHeaders",
            comment="rentacuenta: security headers",
            security_headers_behavior=cloudfront.ResponseSecurityHeadersBehavior(
                content_type_options=cloudfront.ResponseHeadersContentTypeOptions(override=True),
                frame_options=cloudfront.ResponseHeadersFrameOptions(
                    frame_option=cloudfront.HeadersFrameOption.DENY, override=True
                ),
                referrer_policy=cloudfront.ResponseHeadersReferrerPolicy(
                    referrer_policy=cloudfront.HeadersReferrerPolicy.STRICT_ORIGIN_WHEN_CROSS_ORIGIN,
                    override=True,
                ),
                strict_transport_security=cloudfront.ResponseHeadersStrictTransportSecurity(
                    access_control_max_age=Duration.days(365), include_subdomains=True, override=True
                ),
            ),
            custom_headers_behavior=cloudfront.ResponseCustomHeadersBehavior(
                custom_headers=[
                    cloudfront.ResponseCustomHeader(header="Permissions-Policy", value=PERMISSIONS_POLICY, override=True)
                ]
            ),
        )
        # Token routes carry private links: never leak through Referer, never indexed, never stored.
        private_headers = cloudfront.ResponseHeadersPolicy(
            self,
            "PrivateHeaders",
            comment="rentacuenta: private token routes (/t, /r, /i)",
            security_headers_behavior=cloudfront.ResponseSecurityHeadersBehavior(
                content_type_options=cloudfront.ResponseHeadersContentTypeOptions(override=True),
                frame_options=cloudfront.ResponseHeadersFrameOptions(
                    frame_option=cloudfront.HeadersFrameOption.DENY, override=True
                ),
                referrer_policy=cloudfront.ResponseHeadersReferrerPolicy(
                    referrer_policy=cloudfront.HeadersReferrerPolicy.NO_REFERRER, override=True
                ),
                strict_transport_security=cloudfront.ResponseHeadersStrictTransportSecurity(
                    access_control_max_age=Duration.days(365), include_subdomains=True, override=True
                ),
            ),
            custom_headers_behavior=cloudfront.ResponseCustomHeadersBehavior(
                custom_headers=[
                    cloudfront.ResponseCustomHeader(header="Permissions-Policy", value=PERMISSIONS_POLICY, override=True),
                    cloudfront.ResponseCustomHeader(header="X-Robots-Tag", value=PRIVATE_ROBOTS, override=True),
                    cloudfront.ResponseCustomHeader(header="Cache-Control", value=PRIVATE_CACHE_CONTROL, override=True),
                ]
            ),
        )

        rewrite = cloudfront.Function(
            self,
            "RewriteFunction",
            runtime=cloudfront.FunctionRuntime.JS_2_0,
            code=cloudfront.FunctionCode.from_inline(rewrite_function_code(domain_name)),
            comment="Token routes to their shell page; directories to index.html; other hosts to the domain",
        )
        api_strip = cloudfront.Function(
            self,
            "ApiStripFunction",
            runtime=cloudfront.FunctionRuntime.JS_2_0,
            code=cloudfront.FunctionCode.from_inline(API_STRIP_FUNCTION_CODE),
            comment="/api/rpc to /rpc (the stage is the origin path)",
        )

        s3_origin = origins.S3BucketOrigin.with_origin_access_control(self.bucket)

        def site_behavior(policy: cloudfront.ResponseHeadersPolicy) -> cloudfront.BehaviorOptions:
            return cloudfront.BehaviorOptions(
                origin=s3_origin,
                viewer_protocol_policy=cloudfront.ViewerProtocolPolicy.REDIRECT_TO_HTTPS,
                allowed_methods=cloudfront.AllowedMethods.ALLOW_GET_HEAD,
                cache_policy=cloudfront.CachePolicy.CACHING_OPTIMIZED,
                response_headers_policy=policy,
                compress=True,
                function_associations=[
                    cloudfront.FunctionAssociation(
                        function=rewrite, event_type=cloudfront.FunctionEventType.VIEWER_REQUEST
                    )
                ],
            )

        additional = {f"/{route}/*": site_behavior(private_headers) for route in TOKEN_ROUTES}
        # RestApiOrigin: {api-id}.execute-api.{region}.amazonaws.com with origin path "/{stage}".
        additional["/api/*"] = cloudfront.BehaviorOptions(
            origin=origins.RestApiOrigin(api),
            viewer_protocol_policy=cloudfront.ViewerProtocolPolicy.HTTPS_ONLY,
            allowed_methods=cloudfront.AllowedMethods.ALLOW_ALL,
            cache_policy=cloudfront.CachePolicy.CACHING_DISABLED,
            origin_request_policy=cloudfront.OriginRequestPolicy.ALL_VIEWER_EXCEPT_HOST_HEADER,
            response_headers_policy=base_headers,
            function_associations=[
                cloudfront.FunctionAssociation(
                    function=api_strip, event_type=cloudfront.FunctionEventType.VIEWER_REQUEST
                )
            ],
        )

        domain_kwargs = {}
        if domain_name and certificate_arn:
            domain_kwargs = {
                "domain_names": [domain_name, *domain_aliases],
                "certificate": acm.Certificate.from_certificate_arn(self, "Certificate", certificate_arn),
            }

        self.distribution = cloudfront.Distribution(
            self,
            "Distribution",
            comment="rentacuenta web",
            default_root_object="index.html",
            default_behavior=site_behavior(base_headers),
            additional_behaviors=additional,
            # The bucket is private (no ListBucket), so a missing key answers 403. Only 403 is mapped:
            # a 404 from the API (unknown function) must keep its JSON body.
            error_responses=[
                cloudfront.ErrorResponse(
                    http_status=403,
                    response_http_status=404,
                    response_page_path="/404.html",
                    ttl=Duration.seconds(10),
                )
            ],
            minimum_protocol_version=cloudfront.SecurityPolicyProtocol.TLS_V1_2_2021,
            http_version=cloudfront.HttpVersion.HTTP2_AND_3,
            **domain_kwargs,
        )

        # Next writes the metadata images (opengraph-image) without an extension; give them their type.
        s3deploy.BucketDeployment(
            self,
            "DeploySite",
            sources=[s3deploy.Source.asset(site_dir)],
            destination_bucket=self.bucket,
            exclude=["*/opengraph-image", "opengraph-image"],
            distribution=self.distribution,
            distribution_paths=["/*"],
            prune=True,
        )
        s3deploy.BucketDeployment(
            self,
            "DeployOgImages",
            sources=[s3deploy.Source.asset(site_dir)],
            destination_bucket=self.bucket,
            exclude=["*"],
            include=["*/opengraph-image", "opengraph-image"],
            content_type="image/png",
            prune=False,
        )

        self.site_url = f"https://{domain_name}" if domain_name else f"https://{self.distribution.distribution_domain_name}"
        CfnOutput(self, "SiteUrl", value=self.site_url, description="Where the website is served")
        CfnOutput(self, "DistributionDomain", value=self.distribution.distribution_domain_name)

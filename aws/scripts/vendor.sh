#!/usr/bin/env bash
# Installs the Lambda-only third-party packages (APNs: HTTP/2 + ES256) into lambdas/_vendor.
set -euo pipefail
cd "$(dirname "$0")/.."
pip install -r requirements-lambda.txt --platform manylinux2014_aarch64 --implementation cp --python-version 3.12 --only-binary=:all: --target lambdas/_vendor --upgrade

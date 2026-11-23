#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Smoke checks: a quick real-world validation that each wrapper starts and resolves
# the expected upstream binary version or output.

echo "Checking jq..."
./bin/jq --version | grep -Eq '^jq-[0-9]+\.[0-9]+\.[0-9]+$'
./bin/jq '.name' tests/fixtures/sample.json | grep -Fx '"demo"'

echo "Checking yq..."
./bin/yq -V | grep -Eq 'version v[0-9]+\.[0-9]+\.[0-9]+'
./bin/yq '.service.name' tests/fixtures/sample.yaml | grep -Fx 'demo'

echo "Checking actionlint..."
./bin/actionlint -version | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'

echo "Checking hadolint..."
./bin/hadolint --version | grep -Eq '^Haskell Dockerfile Linter [0-9]+\.[0-9]+\.[0-9]+$'
./bin/hadolint tests/fixtures/Dockerfile
if hadolint_output="$(printf 'FROM alpine:latest\n' | ./bin/hadolint - 2>&1)"; then
	echo "Expected Hadolint to reject an unpinned Dockerfile." >&2
	exit 1
fi
printf '%s\n' "$hadolint_output" | grep -q 'DL3007'

echo "Checking trivy..."
./bin/trivy --version | grep -Eq '^Version: [0-9]+\.[0-9]+\.[0-9]+$'
./bin/trivy config tests/fixtures >/dev/null

# Usage: expect_trivy_finding DESCRIPTION EXPECTED_ID COMMAND...
expect_trivy_finding() {
	local description="$1" expected_id="$2"
	shift 2
	if trivy_output="$("$@" 2>&1)"; then
		echo "Expected Trivy to report $description." >&2
		exit 1
	fi
	printf '%s\n' "$trivy_output" | grep -Fq "$expected_id"
}

echo "Checking trivy Dockerfile scan..."
expect_trivy_finding "a root user Dockerfile" DS-0002 \
	./bin/trivy config --exit-code 1 --severity HIGH,CRITICAL tests/fixtures/trivy/dockerfile

echo "Checking trivy Terraform scan..."
expect_trivy_finding "an open SSH security group" AWS-0107 \
	./bin/trivy config --exit-code 1 --severity HIGH,CRITICAL tests/fixtures/trivy/terraform

echo "Checking trivy pip scan..."
expect_trivy_finding "a vulnerable pip requirement" CVE-2018-18074 \
	./bin/trivy fs --scanners vuln --exit-code 1 --severity HIGH,CRITICAL tests/fixtures/trivy/pip

echo "Checking trivy image scan..."
image_tag="cli-tools-smoke/dockerfile:local"
image_dir="$(mktemp -d ".smoke-image-XXXXXX")"
trap 'rm -rf -- "$image_dir"' EXIT
podman build --quiet --tag "$image_tag" tests/fixtures/trivy/dockerfile >/dev/null
podman save --output "$image_dir/image.tar" "$image_tag"
./bin/trivy image --input "/workspace/$image_dir/image.tar" --severity HIGH,CRITICAL | grep -Fq "(alpine"

# Usage: expect_sarif FILE EXPECTED_ID
expect_sarif() {
	local file="$1" expected_id="$2"
	grep -Fq '"version": "2.1.0"' "$file"
	grep -Fq "\"$expected_id\"" "$file"
}

echo "Checking trivy SARIF output..."
sarif_dir="$(mktemp -d ".smoke-sarif-XXXXXX")"
trap 'rm -rf -- "$image_dir" "$sarif_dir"' EXIT
./bin/trivy config --severity HIGH,CRITICAL --format sarif -o "$sarif_dir/dockerfile.sarif" tests/fixtures/trivy/dockerfile
expect_sarif "$sarif_dir/dockerfile.sarif" DS-0002
./bin/trivy config --severity HIGH,CRITICAL --format sarif -o "$sarif_dir/terraform.sarif" tests/fixtures/trivy/terraform
expect_sarif "$sarif_dir/terraform.sarif" AWS-0107
./bin/trivy fs --scanners vuln --severity HIGH,CRITICAL --format sarif -o "$sarif_dir/pip.sarif" tests/fixtures/trivy/pip
expect_sarif "$sarif_dir/pip.sarif" CVE-2018-18074

echo "Checking shellcheck..."
./bin/shellcheck --version | grep -Eq '^version: [0-9]+\.[0-9]+\.[0-9]+$'

echo "Checking markdownlint..."
./bin/markdownlint README.md >/dev/null

echo "Smoke checks passed."

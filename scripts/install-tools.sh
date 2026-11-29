#!/usr/bin/env bash
# Installs the exact tool versions this repository is tested with, on Linux x86-64 (what CI runs on).
# Every download is checked against the SHA-256 written here, so a swapped release file fails the install.
# On a Mac, install the same versions with your package manager instead (see README.md).
set -euo pipefail

TOFU_VERSION=1.13.10
TOFU_SHA256=c1f0d6b34d8328f963d3b1ad10896fae30a6c6890596190ffef477dab991090f
TERRAGRUNT_VERSION=1.2.3
TERRAGRUNT_SHA256=f55f5943f7a5976b1a3675bbbe540cf81bbba3e415c18e980203f0fd664dae6b
TFLINT_VERSION=0.66.0
TFLINT_SHA256=22be11cadc25cd02401e94c0ccc91aa63467debb8485c2a755d98f4c0a9d1e2e

bin="${1:-$HOME/.local/bin}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$bin"

fetch() { # url, expected sha256, file name
  curl -fsSL -o "$tmp/$3" "$1"
  echo "$2  $tmp/$3" | sha256sum -c - >/dev/null
}

fetch "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_amd64.zip" "$TOFU_SHA256" tofu.zip
unzip -oq "$tmp/tofu.zip" tofu -d "$bin"

fetch "https://github.com/gruntwork-io/terragrunt/releases/download/v${TERRAGRUNT_VERSION}/terragrunt_linux_amd64" "$TERRAGRUNT_SHA256" terragrunt
install -m 755 "$tmp/terragrunt" "$bin/terragrunt"

fetch "https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}/tflint_linux_amd64.zip" "$TFLINT_SHA256" tflint.zip
unzip -oq "$tmp/tflint.zip" tflint -d "$bin"

# Make the tools visible to the next steps of a GitHub Actions job.
if [ -n "${GITHUB_PATH:-}" ]; then echo "$bin" >>"$GITHUB_PATH"; fi

# sed reads the whole output. `head -1` would close the pipe early and fail the script under pipefail.
"$bin/tofu" version | sed -n 1p
"$bin/terragrunt" --version
"$bin/tflint" --version | sed -n 1p

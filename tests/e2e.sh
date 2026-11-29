#!/usr/bin/env bash
# Exercises the packaged CLI without touching the Secure Enclave.
# Usage: tests/e2e.sh <repository root> [path to nix-secure-enclave-key]
set -euo pipefail

root=$1
package=${2:-}
fixture="$root/tests/fixtures-public-key"

run() {
  if [[ -n $package ]]; then
    "$package" "$@"
  else
    nix run "$root#default" -- "$@"
  fi
}

require() {
  local haystack=$1 needle=$2 message=$3
  if [[ $haystack != *"$needle"* ]]; then
    echo "FAIL: $message" >&2
    echo "$haystack" >&2
    exit 1
  fi
}

expected_public_key=$(<"$fixture.pub")
public_key=$(run pub --key-file "$fixture")
require "$public_key" "$expected_public_key" "pub did not print the fixture public key"

prompt=$(run github add --type both --prompt-only --key-file "$fixture")
require "$prompt" "gh ssh-key add" "GitHub prompt is missing the registration command"
require "$prompt" "--type signing" "GitHub prompt is missing signing registration"
require "$prompt" "--type authentication" "GitHub prompt is missing authentication registration"

fingerprint=$(/usr/bin/ssh-keygen -lf "$fixture.pub" | awk '{print $2}')
short_fingerprint=${fingerprint#SHA256:}
short_fingerprint=${short_fingerprint:0:12}
short_fingerprint=${short_fingerprint//[\/+:]/-}
require "$prompt" "$short_fingerprint" "GitHub prompt title is missing the public-key fingerprint"
machine_name=$(/usr/sbin/scutil --get LocalHostName | tr ' /:+' '----' | tr -d '=')
require "$prompt" "$machine_name" "GitHub prompt title is missing the macOS machine name"
if [[ $prompt == *"--title 'nix-secure-enclave-key'"* ]]; then
  echo "FAIL: GitHub prompt still uses the static default title" >&2
  exit 1
fi

explicit=$(run github add --type signing --prompt-only --title custom-title --key-file "$fixture")
require "$explicit" "--title 'custom-title'" "GitHub prompt does not preserve an explicit title"

prefixed=$(run github add --type signing --prompt-only --title-prefix git-signing --key-file "$fixture")
require "$prefixed" "git-signing-" "GitHub prompt does not include the title prefix"
require "$prefixed" "-nix-secure-enclave-key'" "GitHub prompt does not include the package title suffix"

doctor=$(run doctor --key-file "$fixture")
require "$doctor" "SecurityKeyProvider" "doctor did not inspect the SSH provider"

if run setup --protection fingerprint >/dev/null 2>&1; then
  echo "FAIL: setup accepted an invalid protection mode" >&2
  exit 1
fi

echo "Packaged macOS E2E tests passed"

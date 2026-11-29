#!/usr/bin/env bash
# Creates real Secure Enclave identities, then signs with both the packaged Git
# signer and Apple's SSH provider to check the generated stubs.
# Usage: tests/e2e-secure-enclave.sh <repository root>
set -euo pipefail

root=$1
temporary=${RUNNER_TEMP:-$(mktemp -d)}
label_prefix="nix-secure-enclave-key-ci-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
package=$(nix build "$root#default" --no-link --print-out-paths)
cli="$package/bin/nix-secure-enclave-key"
signer="$package/bin/nix-secure-enclave-key-git-sign"

for name in signing server; do
  key_file="$temporary/nix-secure-enclave-$name"
  input="$temporary/nix-secure-enclave-$name-input"
  allowed_signers="$temporary/nix-secure-enclave-$name-allowed-signers"

  "$cli" setup --key-file "$key_file" --label "$label_prefix-$name" --protection none
  [[ -f $key_file && -f $key_file.pub ]] || { echo "FAIL: setup did not create $key_file" >&2; exit 1; }
  echo "ci@example.com $(<"$key_file.pub")" >"$allowed_signers"

  echo "Secure Enclave signing E2E" >"$input"
  rm -f "$input.sig"
  "$signer" -Y sign -n git -f "$key_file" "$input"
  /usr/bin/ssh-keygen -Y verify -f "$allowed_signers" -I ci@example.com -n git -s "$input.sig" <"$input"

  rm -f "$input.sig"
  SSH_SK_PROVIDER=/usr/lib/ssh-keychain.dylib /usr/bin/ssh-keygen -Y sign -n git -f "$key_file" "$input" </dev/null
  /usr/bin/ssh-keygen -Y verify -f "$allowed_signers" -I ci@example.com -n git -s "$input.sig" <"$input"
done

echo "Secure Enclave multi-identity E2E passed"

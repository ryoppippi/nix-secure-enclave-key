#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#nushell --command nu

# Creates real Secure Enclave identities, then signs with both the packaged Git
# signer and Apple's SSH provider to check the generated stubs.

def sign-and-verify [
    key_file: string
    input: string
    allowed_signers: string
    sign: closure
] {
    rm --force $"($input).sig"
    do $sign
    open --raw $input | ^/usr/bin/ssh-keygen "-Y" "verify" "-f" $allowed_signers "-I" "ci@example.com" "-n" "git" "-s" $"($input).sig"
}

def main [root: string] {
    let temporary = $env.RUNNER_TEMP? | default (mktemp --directory)
    let label_prefix = $"nix-secure-enclave-key-ci-($env.GITHUB_RUN_ID? | default 'local')-($env.GITHUB_RUN_ATTEMPT? | default '1')"
    let package = ^nix build $"($root)#default" "--no-link" "--print-out-paths" | str trim
    let cli = $package | path join "bin/nix-secure-enclave-key"
    let signer = $package | path join "bin/nix-secure-enclave-key-git-sign"

    let fingerprints = ["signing" "server"] | each {|name|
        let key_file = $temporary | path join $"nix-secure-enclave-($name)"
        let input = $temporary | path join $"nix-secure-enclave-($name)-input"
        let allowed_signers = $temporary | path join $"nix-secure-enclave-($name)-allowed-signers"

        ^$cli "setup" "--key-file" $key_file "--label" $"($label_prefix)-($name)" "--protection" "none"
        if not (($key_file | path exists) and ($"($key_file).pub" | path exists)) {
            error make {msg: $"setup did not create ($key_file)"}
        }
        $"ci@example.com (open --raw $'($key_file).pub' | str trim)\n" | save --force $allowed_signers
        "Secure Enclave signing E2E\n" | save --force $input

        sign-and-verify $key_file $input $allowed_signers {
            ^$signer "-Y" "sign" "-n" "git" "-f" $key_file $input
        }
        sign-and-verify $key_file $input $allowed_signers {
            with-env {SSH_SK_PROVIDER: "/usr/lib/ssh-keychain.dylib"} {
                null | ^/usr/bin/ssh-keygen "-Y" "sign" "-n" "git" "-f" $key_file $input
            }
        }

        ^/usr/bin/ssh-keygen "-lf" $"($key_file).pub" | split row " " | get 1
    }

    if ($fingerprints | uniq | length) != 2 {
        error make {msg: "both labels selected the same Secure Enclave identity"}
    }

    print "Secure Enclave multi-identity E2E passed"
}

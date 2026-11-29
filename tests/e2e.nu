#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#nushell --command nu

# Exercises the packaged CLI without touching the Secure Enclave.

def require [condition: bool, message: string] {
    if not $condition {
        error make {msg: $message}
    }
}

def run-package [root: string, package: string, arguments: list<string>]: nothing -> record {
    if ($package | is-empty) {
        ^nix run $"($root)#default" "--" ...$arguments | complete
    } else {
        ^$package ...$arguments | complete
    }
}

def output [root: string, package: string, arguments: list<string>]: nothing -> string {
    let result = run-package $root $package $arguments
    if $result.exit_code != 0 {
        error make {
            msg: $"nix-secure-enclave-key ($arguments | str join ' ') failed: ($result.stderr)"
        }
    }
    $result.stdout
}

def short-fingerprint [public_file: string]: nothing -> string {
    ^/usr/bin/ssh-keygen "-lf" $public_file
    | split row " "
    | get 1
    | str replace "SHA256:" ""
    | str substring 0..<12
    | str replace --all --regex "[/+:]" "-"
}

def local-machine-name []: nothing -> string {
    ^/usr/sbin/scutil "--get" "LocalHostName"
    | str trim
    | str replace --all --regex "[ /:+]" "-"
    | str replace --all "=" ""
}

def main [root: string, --package: string = ""] {
    let fixture = $root | path join "tests/fixtures-public-key"
    let run = {|arguments| output $root $package $arguments }

    let public_key = do $run ["pub" "--key-file" $fixture]
    require ($public_key | str contains (open --raw $"($fixture).pub" | str trim)) "pub did not print the fixture public key"

    let prompt = do $run [
        "github"
        "add"
        "--type" "both"
        "--prompt-only"
        "--key-file" $fixture
    ]
    require ($prompt | str contains "gh ssh-key add") "GitHub prompt is missing the registration command"
    require ($prompt | str contains "--type signing") "GitHub prompt is missing signing registration"
    require ($prompt | str contains "--type authentication") "GitHub prompt is missing authentication registration"
    require ($prompt | str contains (short-fingerprint $"($fixture).pub")) "GitHub prompt title is missing the public-key fingerprint"
    require ($prompt | str contains (local-machine-name)) "GitHub prompt title is missing the macOS machine name"
    require (not ($prompt | str contains "--title 'nix-secure-enclave-key'")) "GitHub prompt still uses the static default title"

    let explicit = do $run [
        "github"
        "add"
        "--type" "signing"
        "--prompt-only"
        "--title" "custom-title"
        "--key-file" $fixture
    ]
    require ($explicit | str contains "--title 'custom-title'") "GitHub prompt does not preserve an explicit title"

    let prefixed = do $run [
        "github"
        "add"
        "--type" "signing"
        "--prompt-only"
        "--title-prefix" "git-signing"
        "--key-file" $fixture
    ]
    require ($prefixed | str contains "git-signing-") "GitHub prompt does not include the title prefix"
    require ($prefixed | str contains "-nix-secure-enclave-key'") "GitHub prompt does not include the package title suffix"

    let doctor = do $run ["doctor" "--key-file" $fixture]
    require ($doctor | str contains "SecurityKeyProvider") "doctor did not inspect the SSH provider"

    let invalid = run-package $root $package ["setup" "--protection" "fingerprint"]
    require ($invalid.exit_code != 0) "setup accepted an invalid protection mode"

    print "Packaged macOS E2E tests passed"
}

#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#nushell --command nu

# Exercises the packaged CLI without touching the Secure Enclave.

def require [condition: bool, message: string] {
    if not $condition {
        error make {msg: $message}
    }
}

def run-package [root: string, package: string, arguments: list<string>]: nothing -> record {
    ^$package ...$arguments | complete
}

def output [root: string, package: string, arguments: list<string>]: nothing -> string {
    let result = run-package $root $package $arguments
    if $result.exit_code != 0 {
        error make {
            msg: $"secure-enclave-key ($arguments | str join ' ') failed: ($result.stderr)"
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

# Applies a config in a throwaway HOME, so nothing touches the real SSH or Git config.
def check-apply [root: string, package: string] {
    let home = mktemp --directory
    mkdir ($home | path join ".ssh")
    "Host example\n  User me\n" | save ($home | path join ".ssh/config")
    cp $"($root)/tests/fixtures-public-key.pub" $home
    # Link the binaries as a profile would: apply refuses to point Git at a store path.
    let bin = $home | path join "bin"
    mkdir $bin
    for name in ["secure-enclave-key" "secure-enclave-key-git-sign"] {
        ^ln -s ($package | path dirname | path join $name) ($bin | path join $name)
    }
    let sek = $bin | path join "secure-enclave-key"
    let config = $home | path join "config.json"
    {
        "$schema": "https://raw.githubusercontent.com/x-ryoppippi/secure-enclave-key/main/config-schema.json"
        identities: {
            work: {
                keyFile: "~/fixtures-public-key"
                autoEnsure: false
                github: {autoAdd: true, type: "signing"}
            }
        }
        signingIdentity: "work"
        signByDefault: false
    } | to json | save $config
    let isolated = {
        HOME: $home
        XDG_CONFIG_HOME: ($home | path join ".config")
        GIT_CONFIG_GLOBAL: ($home | path join ".gitconfig")
    }

    if ($package | str starts-with "/nix/store/") {
        let refused = with-env $isolated { run-package $root $package ["apply" "--dry-run" "--config" $config] }
        require (
            $refused.exit_code != 0 and ($refused.stderr | str contains "garbage collection")
        ) "apply accepted a signer in the Nix store"
    }

    with-env $isolated {
        let dry = output $root $sek ["apply" "--dry-run" "--config" $config]
        require ($dry | str contains "Would add 'Include secure-enclave-key/config'") "apply --dry-run did not plan the SSH Include"
        require ($dry | str contains "--type signing --title 'work-") "apply --dry-run did not print the GitHub registration"
        require (not ($home | path join ".ssh/secure-enclave-key" | path exists)) "apply --dry-run wrote the SSH snippet"

        # A real apply must never reach GitHub, even when an inherited token would allow it.
        open $config | reject identities.work.github | to json | save --force $config
        output $root $sek ["apply" "--config" $config] | ignore
        let ssh_config = open --raw ($home | path join ".ssh/config")
        require ($ssh_config | str ends-with "\nMatch all\n  Include secure-enclave-key/config\n") "apply did not put the SSH Include last"
        require ($ssh_config | str contains "Host example") "apply dropped the existing SSH config"
        let snippet = open --raw ($home | path join ".ssh/secure-enclave-key/config")
        require ($snippet | str contains $"IdentityFile ($home)/fixtures-public-key") "apply did not write the identity to the SSH snippet"
        require ((^git config --global --get gpg.format | str trim) == "ssh") "apply did not set gpg.format"
        require ((^git config --global --get commit.gpgsign | str trim) == "false") "apply ignored signByDefault"
        require ((^git config --global --get gpg.ssh.program | str trim) == ($bin | path join "secure-enclave-key-git-sign")) "apply did not point Git at the linked signer"

        let again = output $root $sek ["apply" "--config" $config]
        require (not ($again | str contains "Added")) "a second apply changed the SSH config again"
        require (not ($again | str contains "Set git config")) "a second apply changed the Git config again"
    }

    {
        identities: {
            fresh: {
                keyFile: "~/.ssh/id_fresh"
                github: {autoAdd: true}
            }
        }
    } | to json | save --force $config
    with-env $isolated {
        let fresh = output $root $sek ["apply" "--dry-run" "--config" $config]
        require ($fresh | str contains "once it is created") "apply --dry-run failed on an identity that does not exist yet"
        require (not ($fresh | str contains "git config")) "apply planned Git changes without a signingIdentity"
        if ($package | str starts-with "/nix/store/") {
            output $root $package ["apply" "--dry-run" "--config" $config] | ignore
        }
    }

    {
        identities: {
            clash: {keyFile: "~/.ssh/config"}
        }
    } | to json | save --force $config
    with-env ($isolated | merge {HOME: $"($home)/"}) {
        let clash = run-package $root $sek ["apply" "--dry-run" "--config" $config]
        require ($clash.exit_code != 0 and ($clash.stderr | str contains "must not overwrite")) "apply accepted a keyFile that overwrites ~/.ssh/config when HOME ends in /"
    }

    $"{\"identities\": {\"a\": {\"keyFile\": \"k\"}}, \"signingIdentity\": \"a\", \"signbydefault\": true}" | save --force $config
    let invalid = run-package $root $sek ["apply" "--dry-run" "--config" $config]
    require (
        $invalid.exit_code != 0 and ($invalid.stderr | str contains "unknown key 'signbydefault'")
    ) "apply accepted a misspelt key"
    rm --recursive $home
}

def main [root: string, --package: string = ""] {
    let package = if ($package | is-empty) {
        ^nix build $"($root)#default" --no-link --print-out-paths | str trim | path join "bin/secure-enclave-key"
    } else {
        $package
    }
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
    require (not ($prompt | str contains "--title 'secure-enclave-key'")) "GitHub prompt still uses the static default title"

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
    require ($prefixed | str contains "-secure-enclave-key'") "GitHub prompt does not include the package title suffix"

    let doctor = do $run ["doctor" "--key-file" $fixture]
    require ($doctor | str contains "SecurityKeyProvider") "doctor did not inspect the SSH provider"

    let invalid = run-package $root $package ["setup" "--protection" "fingerprint"]
    require ($invalid.exit_code != 0) "setup accepted an invalid protection mode"

    check-apply $root $package

    print "Packaged macOS E2E tests passed"
}

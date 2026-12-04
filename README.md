# secure-enclave-key

> macOS-only tooling for Secure Enclave-backed SSH authentication and Git SSH
> signing, with first-class Nix integration.

`secure-enclave-key` manages macOS CryptoTokenKit identities backed by the
Secure Enclave and exposes them as SSH authentication and Git SSH signing keys.
The private key never leaves the Secure Enclave. The repository contains only
the Swift CLI, Nix integration, and configuration examples; it does not contain
a private key or an exported identity.

The CLI is also installed as `sek`, a short alias for typing it by hand.

> [!NOTE]
> This project was called `nix-secure-enclave-key` until v0.4.0. The
> `programs.nix-secure-enclave-key` options still work with a deprecation
> warning, and default CryptoTokenKit labels keep the old name, so existing
> identities are found without changes.

## Features

- 🍎 **macOS only**: Built on Apple CryptoTokenKit, Secure Enclave, and the
  Apple SSH provider; Linux and other platforms are unsupported.
- 🔐 **Secure Enclave identities**: Create and idempotently manage a macOS
  CryptoTokenKit identity and its non-secret SSH stub or public-key reference.
- 🔑 **SSH login**: Use the key with any SSH server where the public key is
  authorized.
- ✍️ **Git SSH signing**: Sign Git commits with the same Secure Enclave-backed
  key.
- 🐙 **GitHub registration**: Register the public key for authentication,
  signing, or both, while skipping keys that are already registered.
- 📜 **CTK certificates**: Create certificate signing requests and import CTK
  certificates.
- ❄️ **Nix first**: Use the package with nix-darwin and Home Manager without
  running Secure Enclave or GitHub operations as root during activation.

## Requirements

- macOS, for `sc_auth`, Secure Enclave operations, and Apple's SSH provider.
- Homebrew or Nix to install the CLI.
- `gh`, only for GitHub registration; the Nix modules add it automatically
  when registration is enabled.

The project does not generate fallback SSH keys outside the Secure Enclave.

## Quick start

Pick the setup that matches how you manage your Mac:

- **nix-darwin or Home Manager**: import the module and declare the
  identities; activation creates them and configures SSH and Git. See
  [nix-darwin and Home Manager](docs/nix-darwin.md).
- **Homebrew or a Nix profile**: describe the identities in
  `~/.config/secure-enclave-key/config.json` and run
  `secure-enclave-key apply`. See [Config file and `apply`](docs/config-file.md).

  ```text
  brew install x-ryoppippi/tap/secure-enclave-key
  ```

- **By hand**: create an identity with `secure-enclave-key setup` and edit your
  SSH and Git configuration yourself. See [Manual setup](docs/manual-setup.md).

## Documentation

- [nix-darwin and Home Manager](docs/nix-darwin.md): the modules and their options
- [Config file and `apply`](docs/config-file.md): setup without the Nix modules
- [Manual setup](docs/manual-setup.md): the CLI on its own, and how identities and signing work
- [SSH](docs/ssh.md): key file paths, default keys, Touch ID, and per-host identities
- [GitHub](docs/github.md): registering keys and the `gh` scopes it needs
- [CLI reference](docs/cli.md): options and CTK certificate commands
- [Binary cache](docs/binary-cache.md): skip building the Swift toolchain
- [Secretive migration](docs/secretive-migration.md): move from Secretive safely
- [Development](docs/development.md): build, test, and format the repository

## Motivation

I used [Secretive](https://github.com/maxgoedjen/secretive) for a long time and
was happy with its Secure Enclave-backed SSH workflow. The friction was its
GUI-only control path: configuring and operating the key from shell-based
workflows, especially coding agents, was awkward. When the Mac was asleep, a
coding agent could not complete a signing request, which was especially
frustrating for an otherwise declarative and automated workflow.

`secure-enclave-key` keeps the Secure Enclave protection while making the
identity, SSH stub/reference, Git signing, and GitHub registration workflows
available as an explicit CLI and Nix configuration. It talks to macOS
CryptoTokenKit and Apple's SSH provider directly. Secretive remains an
inspiration, not a runtime dependency, and this project never reuses or
deletes its identities.

## Sponsors

<p align="center">
    <a href="https://github.com/sponsors/ryoppippi">
        <picture>
            <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/x-ryoppippi/.github/main/sponsors/sponsors.dark.svg">
            <img src="https://raw.githubusercontent.com/x-ryoppippi/.github/main/sponsors/sponsors.svg" alt="Sponsors">
        </picture>
    </a>
</p>

<p align="center">
    <a href="https://coderabbit.link/ryoppippi">CodeRabbit</a> ·
    <a href="https://blacksmith.sh">Blacksmith</a> ·
    <a href="https://github.com/sponsors/ryoppippi">Sponsor ryoppippi</a>
</p>

## References

- [`sc_auth(8)`](https://keith.github.io/xcode-man-pages/sc_auth.8.html)
- [`ssh-keygen(1)`](https://man.openbsd.org/ssh-keygen)
- [`gh ssh-key add`](https://cli.github.com/manual/gh_ssh-key_add)
- [GitHub SSH signing key API](https://docs.github.com/en/rest/users/ssh-signing-keys)
- [GitHub SSH key API](https://docs.github.com/en/rest/users/keys)
- [Git SSH signing configuration](https://git-scm.com/docs/git-config)
- [Secure Enclave で git commit の署名鍵を管理する](https://www.mizdra.net/entry/2026/08/07/101542)

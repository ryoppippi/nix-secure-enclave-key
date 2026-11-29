# Config file and `apply`

Without nix-darwin or Home Manager, describe the identities in a JSON file and
let `secure-enclave-key apply` set everything up. This works whether the CLI
came from Homebrew or from a Nix profile.

## Install

With Homebrew:

```text
brew install x-ryoppippi/tap/secure-enclave-key
```

With Nix:

```text
nix profile install github:x-ryoppippi/secure-enclave-key
```

The CLI is a standalone macOS binary that depends only on the system. For a
one-off command without installing it, use `nix run`:

```text
nix run github:x-ryoppippi/secure-enclave-key -- doctor
```

`apply` refuses to set up Git signing under `nix run`, because the signer path
it would write lives in the Nix store and disappears with garbage collection.
Install the package first.

## Write the config

The config lives at `~/.config/secure-enclave-key/config.json`
(`$XDG_CONFIG_HOME` is honored). Its keys mirror the
[Nix module's options](nix-darwin.md), and
[`config-schema.json`](../config-schema.json) gives editors completion and
validation:

```json
{
  "$schema": "https://raw.githubusercontent.com/x-ryoppippi/secure-enclave-key/main/config-schema.json",
  "identities": {
    "personal": {
      "keyFile": "~/.ssh/id_enclave_key",
      "label": "nix-secure-enclave-key",
      "github": { "autoAdd": true }
    }
  },
  "signingIdentity": "personal"
}
```

Unknown keys are rejected rather than ignored. `label` above keeps the `setup`
default; when it is omitted, it is derived as `<name>-nix-secure-enclave-key`,
as in the Nix modules. `keyFile` must be a literal path; see
[Key file paths](ssh.md#key-file-paths).

## Apply it

```text
secure-enclave-key apply --dry-run
secure-enclave-key apply
```

`apply` is idempotent. It:

- creates each missing identity and SSH stub;
- writes every identity to `~/.ssh/secure-enclave-key/config`;
- appends `Include secure-enclave-key/config` under `Match all` to the end of
  `~/.ssh/config`, so host-specific rules above it still win;
- sets the global Git signing configuration when `signingIdentity` is set
  (omit it to use the keys for SSH only);
- registers keys with GitHub where `github.autoAdd` is set.

When `~/.ssh/config` is a symlink, for example one managed by Home Manager,
`apply` leaves it alone and prints the lines to add.

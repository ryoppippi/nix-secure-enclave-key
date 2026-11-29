# GitHub

Register the same public key for one or both purposes:

```text
secure-enclave-key github add --type signing
secure-enclave-key github add --type authentication
secure-enclave-key github add --type both
```

Before calling `gh ssh-key add`, the CLI compares the key algorithm and base64
key body with the authenticated account's existing keys. Matching keys are
skipped regardless of their title. If `gh` is not on PATH, unauthenticated, or
cannot access the endpoint, the CLI prints a prompt containing only the public
key path and registration command. It never asks for, prints, or copies the
private key.

Use `--prompt-only` to print those commands without contacting GitHub.

GitHub treats authentication and signing registrations separately, so
`--type both` may add the same public key twice, once for each purpose.

## Automatic registration

With `github.autoAdd = true` in the Nix modules or the config file, `gh` must
be authenticated with permission to read and add SSH authentication and signing
keys. Refresh the GitHub CLI scopes before running `darwin-rebuild switch`,
Home Manager activation, or `apply`:

```text
gh auth refresh --hostname github.com --scopes admin:ssh_signing_key,admin:public_key
```

If the scope refresh or endpoint access is unavailable, activation does not
fail or request a secret; it prints the equivalent `gh ssh-key add` commands
for manual execution.

## Key titles

When `--title` is omitted, the CLI generates a machine-specific title from the
identity prefix, macOS `LocalHostName`, and the first part of the public-key
fingerprint. The default identity is titled like
`secure-enclave-key-macbook-pro-j1lHgxmxJT5g`; a named identity such as
`git-signing` is titled like
`git-signing-macbook-pro-j1lHgxmxJT5g-secure-enclave-key`. This keeps shared
dotfiles readable when multiple Macs register different keys. Set `--title` or
`github.title` when a fixed title is required.

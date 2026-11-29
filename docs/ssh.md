# SSH

The generated key is a general SSH authentication key, not a GitHub-only key.
Every setup in this repository offers each identity to every host through a
`Host *` block with `SecurityKeyProvider /usr/lib/ssh-keychain.dylib`.

## Key file paths

`keyFile` is a literal path: the CLI creates the stub there, Git signs with it,
and the SSH configuration quotes it when it contains spaces or `#`. It may
therefore not contain quotes, backslashes, `%`, `${` or line breaks, which SSH
config would read as syntax. A value that relied on ssh expanding it, such as
`~/.ssh/id_%n` or `${HOME}/.ssh/id`, is rejected; write the path itself
instead. It must also be absolute or start with `~`, so it names the same file
wherever ssh runs.

Every identity is offered to every host. For a key that should reach only one
host, leave it out of the identities and give that host its own `IdentityFile`
block; the identities are still offered to that host as well.

## Default SSH keys

ssh stops trying its default keys, such as `~/.ssh/id_ed25519`, once any
`IdentityFile` applies to a host, and every setup here sets one for all hosts.
To keep using a default key on disk, list it yourself, either for every host or
only for the hosts that need it:

```sshconfig
Host *
  IdentityFile ~/.ssh/id_ed25519
```

Keys loaded into ssh-agent are still offered. With `IdentitiesOnly yes`, a host
offers only agent keys whose file is listed in `IdentityFile`.

## Connect to another SSH server with Touch ID

Create an identity dedicated to interactive SSH login and request biometric
protection when it is created:

```text
secure-enclave-key setup \
  --key-file ~/.ssh/id_enclave_login \
  --label nix-secure-enclave-key-login \
  --protection bio
secure-enclave-key pub --key-file ~/.ssh/id_enclave_login
```

Add the line printed by `pub` to the remote account's `~/.ssh/authorized_keys`,
then configure the local Mac:

```sshconfig
Host my-server
  HostName ssh.example.com
  User your-user
  IdentityFile ~/.ssh/id_enclave_login
  IdentitiesOnly yes
  SecurityKeyProvider /usr/lib/ssh-keychain.dylib
```

Connect normally:

```text
ssh my-server
```

`bio` asks macOS to protect this identity with biometrics and may prompt for
Touch ID when the key is created or used. The file named in `IdentityFile` is a
stub or public-key reference, not the private key. Only the public key belongs
on the server; the Secure Enclave private key cannot be viewed or exported.

## Separate identities for Git signing and SSH servers

Create one identity for unattended Git signing and another for an interactive
server connection. Each identity needs its own label and SSH stub/reference:

```text
secure-enclave-key setup \
  --key-file ~/.ssh/id_git_signing \
  --label git-signing-nix-secure-enclave-key \
  --protection none
secure-enclave-key setup \
  --key-file ~/.ssh/id_remote_server_x \
  --label remote-server-x-ssh-login-key-nix-secure-enclave-key \
  --protection bio

secure-enclave-key pub --key-file ~/.ssh/id_git_signing
secure-enclave-key pub --key-file ~/.ssh/id_remote_server_x
```

Point Git at the signing stub/reference and the SSH client at the server
stub/reference:

```text
git config --global user.signingkey ~/.ssh/id_git_signing
```

```sshconfig
Host remote-server-x
  HostName ssh.example.com
  User your-user
  IdentityFile ~/.ssh/id_remote_server_x
  IdentitiesOnly yes
  SecurityKeyProvider /usr/lib/ssh-keychain.dylib
```

Use the desired `--key-file` when registering a specific identity with GitHub.
The names above are examples; create additional labels, stub/reference paths,
and `Host` blocks for other servers. If several identities are present, the CLI
selects the one with the requested label before writing its stub, so no Secure
Enclave private key is exported.

The Nix modules and `apply` express the same layout with named identities; see
[nix-darwin](nix-darwin.md#multiple-identities).

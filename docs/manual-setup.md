# Manual setup with the CLI

Use the CLI directly when you want to manage the SSH and Git configuration
yourself. Install it as described in [Config file and `apply`](config-file.md#install),
then create the first identity as the logged-in user on the Mac:

```text
secure-enclave-key doctor
secure-enclave-key setup
secure-enclave-key pub
```

The defaults are:

```text
key file:   ~/.ssh/id_enclave_key
label:      nix-secure-enclave-key
protection: none
```

## Protection

`--protection none` creates the Secure Enclave identity without biometric
protection. `--protection bio` requests biometric protection; macOS may require
Touch ID when that identity is created or used. These values are passed to
[`sc_auth(8)`](https://keith.github.io/xcode-man-pages/sc_auth.8.html).

## What `identity ensure` does

`identity ensure` (and `setup`, which runs it) is idempotent:

- it creates a missing CTK identity and SSH stub;
- it leaves an existing pair alone, after checking that both the stub and the
  `.pub` hold that identity's key;
- it rejects an incomplete key/public pair;
- it never deletes an identity.

Only identity creation, `identity list`, and the CTK certificate commands call
`sc_auth`. The CLI reads the identity's public key through the macOS Security
framework and writes the SSH stub itself, so it always selects the identity
with the requested label even when several exist. The stub holds only the
public key and a key handle; the Secure Enclave private key is never written
to disk.

## Git signing

`secure-enclave-key-git-sign` is a drop-in `gpg.ssh.program`. For
`ssh-keygen -Y sign` with a key file that belongs to a Secure Enclave identity,
it asks the Secure Enclave for the signature directly and writes a standard SSH
signature. Every other invocation, including verification, is passed to
`/usr/bin/ssh-keygen` unchanged. Public-key references written by earlier
versions keep working for signing.

## Configure SSH and Git

Configure SSH authentication for all hosts and Git signing:

```text
Host *
  IdentityFile ~/.ssh/id_enclave_key
  SecurityKeyProvider /usr/lib/ssh-keychain.dylib

git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_enclave_key
git config --global gpg.ssh.program "$(command -v secure-enclave-key-git-sign)"
```

Setting `IdentityFile` for every host stops ssh from trying its default keys;
see [Default SSH keys](ssh.md#default-ssh-keys).

The generated key is not GitHub-specific. It can authenticate to any SSH server
where its public key is in `authorized_keys`; see [SSH](ssh.md) and
[GitHub](github.md).

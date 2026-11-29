# CLI reference

The CLI is installed as `secure-enclave-key` and as `sek`, a short alias for
typing it by hand. `secure-enclave-key --help` and `<command> --help` list every
command and option.

## Options

| Argument | Accepted values | Default | Applies to |
| --- | --- | --- | --- |
| `--key-file` | Path to the SSH stub or public-key reference; its public key is `<path>.pub` | `~/.ssh/id_enclave_key` | `setup`, `identity ensure`, `ssh ensure`, `pub`, `github add`, `doctor` |
| `--label` | Any non-empty CryptoTokenKit identity label | `nix-secure-enclave-key` | `setup`, `identity ensure`, `ssh ensure` |
| `--protection` | `none`: no biometric protection; `bio`: biometric protection, which may require Touch ID | `none` | `setup`, `identity ensure`, `ssh ensure` |
| `--copy` | Flag; no value | Off | `pub` |
| `--type` | `signing`, `authentication`, or `both` | `both` | `github add` |
| `--title` | Any GitHub SSH key title | Generated from the identity prefix, machine name, and public-key fingerprint | `github add` |
| `--title-prefix` | Any title prefix; normally an identity attribute name | `secure-enclave-key` | `github add` |
| `--prompt-only` | Flag; no GitHub API or write is performed | Off | `github add` |
| `--config` | Path to an `apply` config file | `~/.config/secure-enclave-key/config.json` | `apply` |
| `--dry-run` | Flag; prints the changes without making them | Off | `apply` |

`none` is the non-biometric mode. `bio` requests biometric protection for the
Secure Enclave identity and may require Touch ID when the identity is created
or the key is used. `--type` selects GitHub's signing-key endpoint,
authentication-key endpoint, or both. Existing GitHub keys are matched by
algorithm and key body, not by title. When `--title` is omitted,
`--title-prefix` controls the identity portion of the generated
machine-specific title.

## CTK certificate operations

The CTK identity can also be used outside SSH:

```text
secure-enclave-key identity list
secure-enclave-key ctk csr <public-key-hash> <output-file>
secure-enclave-key ctk import-certificate <certificate-file>
```

`ctk csr` takes an identity hash from `identity list` and the output-file path
for the CSR; `ctk import-certificate` takes the certificate-file path to import.
These commands preserve the broader CryptoTokenKit identity model and do not
assume that every identity is an SSH identity.

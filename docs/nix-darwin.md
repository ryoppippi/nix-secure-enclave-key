# nix-darwin and Home Manager

The nix-darwin module is the primary integration and does not require Home
Manager. It installs the package, configures the system SSH client, configures
Git SSH signing, and runs local identity setup as the primary user during
activation. A [Home Manager module](#home-manager) with the same options is
also available.

The flake exposes `packages.<system>.default`, `darwinModules.default`,
`homeManagerModules.default`, and `overlays.default`. To skip building the
Swift toolchain, see [Binary cache](binary-cache.md).

## nix-darwin

Set `system.primaryUser`, then configure the module in the system configuration:

```nix
{
  inputs.secure-enclave-key.url = "github:x-ryoppippi/secure-enclave-key";

  modules = [
    inputs.secure-enclave-key.darwinModules.default
    ({ ... }: {
      system.primaryUser = "your-macOS-user";

      programs.secure-enclave-key = {
        enable = true; # Install the package and configure SSH/Git integration.
        identities = {
          git-signing = {
            keyFile = "~/.ssh/id_enclave_key"; # Non-secret SSH stub/reference for login and signing.
            label = "nix-secure-enclave-key"; # Reuse this existing CryptoTokenKit identity.
            protection = "none"; # "bio" requests biometric protection and may require Touch ID.
            autoEnsure = true; # Create the identity and SSH stub/reference during activation.
            github = {
              autoAdd = false; # Set true to register the public key during activation.
              type = "both"; # Register SSH authentication, Git signing, or both.
              # title defaults to a machine- and public-key-specific value; set it to override that title.
            };
          };
        };
        signingIdentity = "git-signing"; # Select the identity used by Git SSH signing.
        signByDefault = true; # Sign Git commits and tags with the Secure Enclave-backed key.
      };
    })
  ];
}
```

`autoEnsure` invokes `identity ensure` as the configured primary user, not as
root. `github.autoAdd` is disabled by default. When enabled, nix-darwin adds
`gh` to the system package set and invokes `github add` as the primary user;
the CLI compares the public key first and skips keys already registered with
GitHub. This means `darwin-rebuild switch` can complete the local setup and,
optionally, both GitHub registrations without Home Manager. See
[GitHub](github.md) for the scopes `gh` needs.

## Identities

`identities` is a named attribute set, also when only one identity is
configured. Attribute names are arbitrary.

- **`label`:** when omitted, it is derived as
  `<attribute-name>-nix-secure-enclave-key`, the name used before the rename.
  Two identities must not share a label, because a label names the Secure
  Enclave key.
- **`keyFile`:** each identity needs its own, and it must be a literal path;
  see [Key file paths](ssh.md#key-file-paths).
- **`signingIdentity`:** optional. Without it, the module leaves Git alone and
  uses the identities for SSH only.
- **`github.title`:** when omitted, the module passes the attribute name to
  the CLI, so the generated GitHub title also includes the Mac name and
  public-key fingerprint.

The former top-level `keyFile`, `label`, `protection`, `autoEnsure`, and
`github` options are not accepted; move them under a named identity, and set
`signingIdentity` to keep Git signing.

### Multiple identities

When Git signing and SSH login should use different identities, add another
attribute:

```nix
{
  programs.secure-enclave-key = {
    enable = true; # Install the package and configure SSH/Git integration.
    identities = {
      git-signing = {
        keyFile = "~/.ssh/id_git_signing"; # Non-secret stub used for Git signing.
        protection = "none"; # Allow unattended signing without Touch ID.
        # label defaults to "git-signing-nix-secure-enclave-key".
        github.autoAdd = true; # Register this identity with GitHub during activation.
        # github.title defaults to a machine- and public-key-specific value.
      };
      remote-server-x-ssh-login-key = {
        keyFile = "~/.ssh/id_remote_server_x"; # Non-secret stub used for this SSH host.
        protection = "bio"; # Request Touch ID protection when the key is used.
        # label defaults to "remote-server-x-ssh-login-key-nix-secure-enclave-key".
      };
    };
    signingIdentity = "git-signing"; # Select the identity used by Git SSH signing.
    signByDefault = true; # Sign Git commits and tags by default.
  };
}
```

All named identities are added to the SSH configuration for every host. Select
a particular server identity with a host-specific block, for example:

```sshconfig
Host remote-server-x
  HostName ssh.example.com
  User your-user
  IdentityFile ~/.ssh/id_remote_server_x
  IdentitiesOnly yes
  SecurityKeyProvider /usr/lib/ssh-keychain.dylib
```

## Home Manager

Home Manager is optional. Import its module and use the same
`programs.secure-enclave-key` options:

```nix
{
  imports = [ inputs.secure-enclave-key.homeManagerModules.default ];

  programs.secure-enclave-key = {
    enable = true; # Install the package and configure SSH/Git integration.
    identities = {
      git-signing = {
        keyFile = "~/.ssh/id_enclave_key"; # SSH stub/reference for login and Git signing; its public key is in the .pub file.
        label = "nix-secure-enclave-key"; # Reuse this existing CryptoTokenKit identity.
        protection = "none"; # "none" skips biometric protection; "bio" requests it and may require Touch ID.
        autoEnsure = true; # Create the missing identity and SSH stub/reference during user activation.
        github = {
          autoAdd = false; # Register the public key during activation; disabled by default because this writes to GitHub.
          type = "both"; # Register the key for SSH authentication, Git signing, or both.
          # title defaults to a machine- and public-key-specific value; set it to override that title.
        };
      };
    };
    signingIdentity = "git-signing"; # Select the identity used by Git SSH signing.
    signByDefault = true; # Make Git SSH signing the default for commits and tags.
  };
}
```

When `autoEnsure` is enabled, the same operations run during user activation.
GitHub registration remains skipped unless `github.autoAdd = true` is
explicitly set.

For a real-world configuration, see the Home Manager module in use in
[ryoppippi's dotfiles](https://github.com/ryoppippi/dotfiles/blob/d263d8f4485dab1bf0745f4f48977d76f9a338cb/flake.nix#L629-L646),
where it is imported through nix-darwin's Home Manager integration.

## Renamed options

The project was called `nix-secure-enclave-key` until v0.4.0. The
`programs.nix-secure-enclave-key` options still work with a deprecation
warning, and default CryptoTokenKit labels keep the old name, so existing
identities are found without changes.

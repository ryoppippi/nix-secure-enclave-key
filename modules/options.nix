{ lib, pkgs, ... }:

{
  imports = [
    (lib.mkRenamedOptionModule
      [ "programs" "nix-secure-enclave-key" ]
      [ "programs" "secure-enclave-key" ]
    )
  ];

  options.programs.secure-enclave-key = {
    enable = lib.mkEnableOption "secure-enclave-key";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../package.nix { };
      defaultText = lib.literalMD "this flake's `packages.<system>.default` when the module comes from the flake";
      description = "The secure-enclave-key package to install and to call from activation and Git.";
    };

    shortAlias = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install `sek` as a short alias of `secure-enclave-key`. Disabling it rebuilds the package, which the binary cache does not hold.";
    };

    identities = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            keyFile = lib.mkOption {
              type = lib.types.str;
              description = "Literal path to this identity's non-secret SSH stub or public-key reference; the public key is read from the matching .pub file. It is quoted for SSH config as needed, so quotes, backslashes, %, \${ and line breaks are rejected rather than passed to ssh as syntax.";
            };

            label = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "CryptoTokenKit label for this identity. When omitted, it is derived as <name>-nix-secure-enclave-key.";
            };

            protection = lib.mkOption {
              type = lib.types.enum [
                "none"
                "bio"
              ];
              default = "none";
              description = "Secure Enclave protection for this identity. none is suitable for unattended use; bio may require Touch ID.";
            };

            autoEnsure = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Ensure this identity and SSH stub/reference during activation.";
            };

            github.autoAdd = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Register this identity's public key with GitHub during activation.";
            };

            github.type = lib.mkOption {
              type = lib.types.enum [
                "signing"
                "authentication"
                "both"
              ];
              default = "both";
              description = "GitHub key purpose for this identity when autoAdd is enabled.";
            };

            github.title = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "GitHub title for this identity when it is registered. When omitted, it is generated from the identity name, macOS machine name, and public-key fingerprint.";
            };
          };
        }
      );
      default = { };
      description = "Named Secure Enclave identities. At least one identity is required when the module is enabled; all identities are added to SSH configuration, and the one selected by signingIdentity, if any, is used for Git signing.";
    };

    signingIdentity = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Name of the identity in identities to use for Git signing. When null, Git configuration is left untouched and the identities are used for SSH only.";
    };

    signByDefault = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether Git commits and tags should be SSH-signed by default. Applies only when signingIdentity is set.";
    };

  };
}

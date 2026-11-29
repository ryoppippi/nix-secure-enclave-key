{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.secure-enclave-key;
  ssh = import ./ssh.nix { inherit lib; };
  package = if cfg.shortAlias then cfg.package else cfg.package.override { shortAlias = false; };
  security-key-provider = "/usr/lib/ssh-keychain.dylib";
  resolve-key-file =
    keyFile:
    if lib.hasPrefix "~/" keyFile then
      "${config.home.homeDirectory}/${lib.removePrefix "~/" keyFile}"
    else
      keyFile;
  identities = lib.mapAttrsToList (
    name: identity:
    let
      # Keep the old name: identities created before the rename carry this label.
      label = if identity.label == null then "${name}-nix-secure-enclave-key" else identity.label;
      title-prefix = name;
    in
    identity
    // {
      inherit name label title-prefix;
      resolvedKeyFile = resolve-key-file identity.keyFile;
    }
  ) cfg.identities;
  signing-identity-name = cfg.signingIdentity;
  signing-identity = lib.findFirst (identity: identity.name == signing-identity-name) null identities;
  has-auto-ensure = lib.any (identity: identity.autoEnsure) identities;
  has-github-auto-add = lib.any (identity: identity.github.autoAdd) identities;
  signing-key-file = if signing-identity == null then "" else signing-identity.resolvedKeyFile;
  ensure-commands = lib.concatMapStringsSep "\n" (
    identity:
    lib.optionalString identity.autoEnsure ''
      ${package}/bin/secure-enclave-key identity ensure \
        --key-file ${lib.escapeShellArg identity.resolvedKeyFile} \
        --label ${lib.escapeShellArg identity.label} \
        --protection ${lib.escapeShellArg identity.protection}
    ''
  ) identities;
  github-add-commands = lib.concatMapStringsSep "\n" (
    identity:
    let
      github-title-argument =
        if identity.github.title == null then
          "--title-prefix ${lib.escapeShellArg identity.title-prefix}"
        else
          "--title ${lib.escapeShellArg identity.github.title}";
    in
    lib.optionalString identity.github.autoAdd ''
      ${package}/bin/secure-enclave-key github add \
        --key-file ${lib.escapeShellArg identity.resolvedKeyFile} \
        --type ${lib.escapeShellArg identity.github.type} \
        ${github-title-argument}
    ''
  ) identities;
  github-activation-dependencies =
    if has-auto-ensure then [ "secure-enclave-key-ensure" ] else [ "writeBoundary" ];
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.identities != { };
        message = "programs.secure-enclave-key.identities must contain at least one identity.";
      }
      {
        assertion = cfg.signingIdentity == null || signing-identity != null;
        message = "programs.secure-enclave-key.signingIdentity must name one of the configured identities.";
      }
      {
        # A label names the Secure Enclave key, so two identities with one label would share it.
        assertion = lib.allUnique (map (identity: identity.label) identities);
        message = "programs.secure-enclave-key.identities must not share a label.";
      }
      {
        assertion = lib.all (identity: ssh.representable-identity-file identity.keyFile) identities;
        message = "programs.secure-enclave-key.identities.*.keyFile must be an absolute or ~-prefixed literal path without quotes, a backslash, %, \${ or a line break, which SSH config reads as syntax.";
      }
      {
        assertion = lib.allUnique (map (identity: ssh.normalize-path identity.resolvedKeyFile) identities);
        message = "programs.secure-enclave-key.identities must each use their own keyFile.";
      }
    ];

    home.packages = [ package ] ++ lib.optional has-github-auto-add pkgs.gh;

    programs.ssh = {
      enable = lib.mkDefault true;
      enableDefaultConfig = lib.mkDefault false;
      settings."*" = {
        IdentityFile = map (identity: ssh.quote-identity-file identity.keyFile) identities;
        SecurityKeyProvider = security-key-provider;
      };
    };

    programs.git = lib.mkIf (signing-identity != null) {
      enable = lib.mkDefault true;
      signing = {
        key = signing-key-file;
        inherit (cfg) signByDefault;
        signer = "${package}/bin/secure-enclave-key-git-sign";
      };
      settings = {
        gpg.format = "ssh";
        gpg.ssh.program = "${package}/bin/secure-enclave-key-git-sign";
        user.signingkey = signing-key-file;
      };
    };

    home.activation.secure-enclave-key-ensure = lib.mkIf has-auto-ensure (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ensure-commands
    );

    home.activation.secure-enclave-key-github-add = lib.mkIf has-github-auto-add (
      lib.hm.dag.entryAfter github-activation-dependencies ''
        export PATH="${pkgs.gh}/bin:$PATH"
        ${github-add-commands}
      ''
    );
  };
}

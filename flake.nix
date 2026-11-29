{
  description = "Nix-packaged Secure Enclave-backed SSH authentication and Git SSH signing for macOS";

  nixConfig = {
    extra-substituters = [ "https://ryoppippi.cachix.org" ];
    extra-trusted-public-keys = [
      "ryoppippi.cachix.org-1:b2LbtWNvJeL/qb1B6TYOMK+apaCps4SCbzlPRfSQIms="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { withSystem, ... }:
      let
        # Default to the package built from this flake's own lock, the one CI
        # pushes to the binary cache, rather than one from the consumer's pkgs.
        withCachedPackage =
          module:
          { lib, pkgs, ... }:
          {
            imports = [ module ];
            programs.secure-enclave-key.package = lib.mkDefault (
              withSystem pkgs.stdenv.hostPlatform.system ({ config, ... }: config.packages.default)
            );
          };
      in
      {
        systems = [
          "aarch64-darwin"
        ];

        perSystem =
          { pkgs, ... }:
          {
            packages.default = pkgs.callPackage ./package.nix { };
          };

        flake = {
          overlays.default = final: _prev: {
            secure-enclave-key = final.callPackage ./package.nix { };
            nix-secure-enclave-key = final.secure-enclave-key;
          };

          darwinModules.default = withCachedPackage ./modules/darwin-module.nix;
          homeManagerModules.default = withCachedPackage ./modules/home-manager-module.nix;
        };
      }
    );
}

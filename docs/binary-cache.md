# Binary cache

CI pushes the package built from this flake's own lock to
[ryoppippi.cachix.org](https://ryoppippi.cachix.org). Without it, the first
build downloads nixpkgs' Swift toolchain (about 700 MiB) and compiles the CLI.

To use the cache from your own flake, add the substituter to your Nix
configuration, for example in nix-darwin:

```nix
nix.settings = {
  extra-substituters = [ "https://ryoppippi.cachix.org" ];
  extra-trusted-public-keys = [
    "ryoppippi.cachix.org-1:b2LbtWNvJeL/qb1B6TYOMK+apaCps4SCbzlPRfSQIms="
  ];
};
```

The modules install this flake's `packages.<system>.default` by default. The
cache only has that build, so it misses when you set
`inputs.secure-enclave-key.inputs.nixpkgs.follows`, because the package is then
built against your nixpkgs. Set `programs.secure-enclave-key.package` to
install a different build.

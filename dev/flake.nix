{
  description = "Development checks for secure-enclave-key";

  nixConfig = {
    extra-substituters = [ "https://ryoppippi.cachix.org" ];
    extra-trusted-public-keys = [
      "ryoppippi.cachix.org-1:b2LbtWNvJeL/qb1B6TYOMK+apaCps4SCbzlPRfSQIms="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    # No nixpkgs follows: on its own nixpkgs, hk matches the build on ryoppippi.cachix.org instead of compiling locally.
    repo-hooks.url = "github:x-ryoppippi/repo-hooks.nix";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    root = {
      url = "..";
      inputs.flake-parts.follows = "flake-parts";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        inputs.treefmt-nix.flakeModule
        inputs.repo-hooks.flakeModules.default
      ];

      systems = [
        "aarch64-darwin"
      ];

      perSystem =
        {
          config,
          inputs',
          pkgs,
          ...
        }:
        let
          package = inputs'.root.packages.default;
          treefmt = pkgs.lib.getExe config.treefmt.build.wrapper;
          renovate-config-validator = {
            glob = [
              "**/renovate.json"
              "**/renovate.json5"
            ];
            check = "${pkgs.lib.getExe' pkgs.renovate "renovate-config-validator"} --strict";
          };
          darwin-system = inputs.nix-darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            modules = [
              inputs.root.darwinModules.default
              (_: {
                system.primaryUser = "nobody";
                system.stateVersion = 6;
                programs.secure-enclave-key = {
                  enable = true;
                  identities = {
                    git-signing = {
                      keyFile = "~/.ssh/id_git_signing";
                      protection = "none";
                      github.autoAdd = true;
                    };
                    remote-server-x-ssh-login-key = {
                      keyFile = "~/.ssh/id_remote_server_x";
                      protection = "bio";
                    };
                  };
                  signingIdentity = "git-signing";
                };
              })
            ];
          };
          darwin-config = darwin-system.config;
          legacy-config-evaluation =
            builtins.tryEval
              (inputs.nix-darwin.lib.darwinSystem {
                system = "aarch64-darwin";
                modules = [
                  inputs.root.darwinModules.default
                  (_: {
                    system.primaryUser = "nobody";
                    system.stateVersion = 6;
                    programs.nix-secure-enclave-key = {
                      enable = true;
                      keyFile = "~/.ssh/id_legacy";
                      label = "legacy";
                      protection = "none";
                      autoEnsure = true;
                      github.autoAdd = false;
                    };
                  })
                ];
              }).config.system.build.toplevel.drvPath;
          renamed-option-config =
            (inputs.nix-darwin.lib.darwinSystem {
              system = "aarch64-darwin";
              modules = [
                inputs.root.darwinModules.default
                (_: {
                  system.primaryUser = "nobody";
                  system.stateVersion = 6;
                  programs.nix-secure-enclave-key = {
                    enable = true;
                    identities.old.keyFile = "~/.ssh/id_old";
                    signingIdentity = "old";
                  };
                })
              ];
            }).config;
          shared-label-evaluation =
            builtins.tryEval
              (inputs.nix-darwin.lib.darwinSystem {
                system = "aarch64-darwin";
                modules = [
                  inputs.root.darwinModules.default
                  (_: {
                    system.primaryUser = "nobody";
                    system.stateVersion = 6;
                    programs.secure-enclave-key = {
                      enable = true;
                      identities.a = {
                        keyFile = "~/.ssh/id_a";
                        label = "b-nix-secure-enclave-key";
                      };
                      identities.b.keyFile = "~/.ssh/id_b";
                    };
                  })
                ];
              }).config.system.build.toplevel.drvPath;
          ssh-only-system = inputs.nix-darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            modules = [
              inputs.root.darwinModules.default
              (_: {
                system.primaryUser = "nobody";
                system.stateVersion = 6;
                programs.secure-enclave-key = {
                  enable = true;
                  identities.ssh.keyFile = "~/.ssh/id ssh#1";
                };
              })
            ];
          };
        in
        {
          treefmt = {
            projectRoot = ./..;
            projectRootFile = null;
            programs = {
              nixfmt.enable = true;
              deadnix.enable = true;
              statix.enable = true;
              typos = {
                enable = true;
                configFile = "${./../typos.toml}";
              };
            };
            settings.formatter = {
              nufmt = {
                command = pkgs.lib.getExe pkgs.nufmt;
                includes = [ "*.nu" ];
              };
              actionlint = {
                command = pkgs.lib.getExe pkgs.actionlint;
                # actionlint does not know `parallel` step groups yet (rhysd/actionlint#693).
                options = [
                  "-ignore"
                  "step must run script with \"run\" section or run action with \"uses\" section"
                ];
                includes = [
                  ".github/workflows/*.yaml"
                  ".github/workflows/*.yml"
                ];
              };
              # nixpkgs' swift-format is built with swiftpm, which is often missing
              # from the binary cache; the Xcode toolchain on macOS ships it.
              swift-format = {
                command = "/usr/bin/swift";
                options = [
                  "format"
                  "--in-place"
                ];
                includes = [ "*.swift" ];
              };
            };
          };

          checks.packaged-e2e =
            pkgs.runCommand "secure-enclave-key-packaged-e2e" { nativeBuildInputs = [ pkgs.git ]; }
              ''
                ${pkgs.lib.getExe pkgs.nushell} ${./../tests/e2e.nu} ${./..} --package ${package}/bin/secure-enclave-key
                touch "$out"
              '';

          checks.darwin-module = darwin-system.config.system.build.toplevel;

          checks.darwin-module-config =
            assert pkgs.lib.hasInfix "IdentityFile ~/.ssh/id_git_signing"
              darwin-config.programs.ssh.extraConfig;
            assert pkgs.lib.hasInfix "IdentityFile ~/.ssh/id_remote_server_x"
              darwin-config.programs.ssh.extraConfig;
            assert pkgs.lib.hasInfix "SecurityKeyProvider /usr/lib/ssh-keychain.dylib"
              darwin-config.programs.ssh.extraConfig;
            assert pkgs.lib.hasInfix "--protection none"
              darwin-config.system.activationScripts.postActivation.text;
            assert pkgs.lib.hasInfix "--protection bio"
              darwin-config.system.activationScripts.postActivation.text;
            assert pkgs.lib.hasInfix "--title-prefix git-signing"
              darwin-config.system.activationScripts.postActivation.text;
            assert pkgs.lib.hasInfix "user.signingkey /Users/nobody/.ssh/id_git_signing"
              darwin-config.system.activationScripts.postActivation.text;
            assert pkgs.lib.hasInfix "-git-${pkgs.git.version}/bin/git config --global gpg.format ssh"
              darwin-config.system.activationScripts.postActivation.text;
            assert !pkgs.lib.hasInfix "/usr/bin/git" darwin-config.system.activationScripts.postActivation.text;
            pkgs.runCommand "secure-enclave-key-darwin-module-config" { } "touch $out";

          checks.short-alias = pkgs.runCommand "secure-enclave-key-short-alias" { } ''
            ${package}/bin/sek --help | grep -q "USAGE: sek"
            touch "$out"
          '';

          checks.renamed-option-accepted =
            assert pkgs.lib.hasInfix "IdentityFile ~/.ssh/id_old"
              renamed-option-config.programs.ssh.extraConfig;
            pkgs.runCommand "secure-enclave-key-renamed-option-accepted" { } "touch $out";

          checks.ssh-only-config =
            assert pkgs.lib.hasInfix "IdentityFile \"~/.ssh/id ssh#1\""
              ssh-only-system.config.programs.ssh.extraConfig;
            assert
              !pkgs.lib.hasInfix "gpg.format" ssh-only-system.config.system.activationScripts.postActivation.text;
            ssh-only-system.config.system.build.toplevel;

          checks.shared-label-rejected =
            assert !shared-label-evaluation.success;
            pkgs.runCommand "secure-enclave-key-shared-label-rejected" { } "touch $out";

          checks.legacy-config-rejected =
            assert !legacy-config-evaluation.success;
            pkgs.runCommand "secure-enclave-key-legacy-config-rejected" { } "touch $out";

          checks.renovate-config =
            pkgs.runCommand "secure-enclave-key-renovate-config"
              {
                nativeBuildInputs = [ pkgs.renovate ];
              }
              ''
                renovate-config-validator --strict ${./../.github/renovate.json5}
                touch "$out"
              '';

          repo-hooks = {
            check.enable = false;
            settings.hooks = {
              pre-commit = {
                fix = true;
                stash = "git";
                steps = {
                  inherit renovate-config-validator;
                  treefmt = {
                    glob = "**/*";
                    check = "${treefmt} --fail-on-change --no-cache {{files}}";
                    fix = "${treefmt} {{files}}";
                  };
                };
              };
              pre-push.steps = {
                inherit renovate-config-validator;
                treefmt = {
                  glob = "**/*";
                  check = "${treefmt} --fail-on-change";
                };
              };
            };
          };

          devShells.default = pkgs.mkShellNoCC {
            inherit (config.repo-hooks) shellHook;
            packages = [
              config.repo-hooks.runner
              config.treefmt.build.wrapper
              pkgs.just
              pkgs.nixd
              pkgs.typos
            ];
          };
        };
    };
}

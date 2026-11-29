# Development

The CLI is a Swift package whose only dependency is
[swift-argument-parser](https://github.com/apple/swift-argument-parser), linked
statically, so the installed package depends on nothing outside macOS. The
end-to-end tests are Nushell scripts that fetch Nushell through `nix shell`
when run. The `justfile` holds the commands CI runs; `just` lists them:

```text
just test       # swift test with the Xcode toolchain
just nix-build  # build the package with nixpkgs' Swift compiler
just fmt        # format the repository
just check      # flake and nix-darwin module checks
just e2e        # packaged CLI end-to-end tests
```

`dev/` holds the formatter, flake checks, and development shell.

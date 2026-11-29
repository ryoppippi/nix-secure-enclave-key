# List the available recipes.
default:
    @just --list

# Build the Swift package with the Xcode toolchain.
build:
    swift build

# Run the Swift unit tests with the Xcode toolchain.
test:
    swift test

# Build the Nix package.
nix-build:
    nix build .#default --no-link --print-build-logs

# Format every file in the repository.
fmt:
    cd dev && nix fmt

# Fail if any file is not formatted.
fmt-check:
    cd dev && nix fmt -- --fail-on-change

# Fail on whitespace errors in the latest commit.
whitespace:
    git diff --check HEAD^ HEAD

# Run the flake checks, including the nix-darwin module checks.
check:
    cd dev && nix flake check -L

# Exercise the packaged CLI without touching the Secure Enclave.
e2e:
    ./tests/e2e.nu .

# Create real Secure Enclave identities and sign with them.
e2e-secure-enclave:
    ./tests/e2e-secure-enclave.nu .

# Push the package built from this flake's lock to the binary cache.
cache-push:
    nix build .#default --no-link --print-out-paths | nix run --inputs-from . nixpkgs#cachix -- push ryoppippi

# Build universal macOS binaries into a release archive under dist/.
dist tag:
    swift build -c release --arch arm64 --arch x86_64
    mkdir -p dist
    tar -czf "dist/nix-secure-enclave-key-{{tag}}-macos-universal.tar.gz" -C "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)" nix-secure-enclave-key nix-secure-enclave-key-git-sign

# Print the Homebrew formula for the release archive built by `dist`.
homebrew-formula tag:
    @sed -e "s/@VERSION@/{{trim_start_match(tag, 'v')}}/g" -e "s/@SHA256@/$(shasum -a 256 'dist/nix-secure-enclave-key-{{tag}}-macos-universal.tar.gz' | cut -d ' ' -f 1)/g" packaging/homebrew/nix-secure-enclave-key.rb

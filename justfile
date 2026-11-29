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
    ./tests/e2e.sh .

# Create real Secure Enclave identities and sign with them.
e2e-secure-enclave:
    ./tests/e2e-secure-enclave.sh .

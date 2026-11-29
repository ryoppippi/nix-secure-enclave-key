// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "nix-secure-enclave-key",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "nix-secure-enclave-key", targets: ["NixSecureEnclaveKeyCLI"]),
    .executable(name: "nix-secure-enclave-key-git-sign", targets: ["NixSecureEnclaveKeyGitSign"]),
  ],
  dependencies: [
    // Keep in step with nixpkgs' swift-argument-parser, whose source package.nix builds.
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2")
  ],
  targets: [
    .target(
      name: "SecureEnclaveKey",
      linkerSettings: [
        .linkedFramework("Security"),
        .linkedFramework("SystemConfiguration"),
      ]
    ),
    .executableTarget(
      name: "NixSecureEnclaveKeyCLI",
      dependencies: ["SecureEnclaveKey", .product(name: "ArgumentParser", package: "swift-argument-parser")]
    ),
    .executableTarget(name: "NixSecureEnclaveKeyGitSign", dependencies: ["SecureEnclaveKey"]),
    .testTarget(
      name: "SecureEnclaveKeyTests",
      dependencies: ["SecureEnclaveKey"],
      path: "tests/SecureEnclaveKeyTests"
    ),
  ]
)

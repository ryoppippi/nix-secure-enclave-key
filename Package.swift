// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "nix-secure-enclave-key",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "nix-secure-enclave-key", targets: ["NixSecureEnclaveKeyCLI"]),
    .executable(name: "nix-secure-enclave-key-git-sign", targets: ["NixSecureEnclaveKeyGitSign"]),
  ],
  targets: [
    .target(
      name: "SecureEnclaveKey",
      linkerSettings: [
        .linkedFramework("Security"),
        .linkedFramework("SystemConfiguration"),
      ]
    ),
    .executableTarget(name: "NixSecureEnclaveKeyCLI", dependencies: ["SecureEnclaveKey"]),
    .executableTarget(name: "NixSecureEnclaveKeyGitSign", dependencies: ["SecureEnclaveKey"]),
    .testTarget(
      name: "SecureEnclaveKeyTests",
      dependencies: ["SecureEnclaveKey"],
      path: "tests/SecureEnclaveKeyTests"
    ),
  ]
)

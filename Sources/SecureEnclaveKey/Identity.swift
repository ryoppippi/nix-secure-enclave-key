import Foundation

public enum Protection: String, CaseIterable, Sendable {
  case none
  case bio
}

public struct KeyPaths: Sendable {
  public let keyFile: String
  public let publicFile: String

  public init(_ keyFile: String) {
    let expanded = NSString(string: keyFile).expandingTildeInPath
    self.keyFile = URL(fileURLWithPath: expanded).absoluteURL.path
    self.publicFile = self.keyFile + ".pub"
  }

  public var keyExists: Bool { FileManager.default.fileExists(atPath: keyFile) }
  public var publicExists: Bool { FileManager.default.fileExists(atPath: publicFile) }

  public func requireCompletePair() throws {
    if keyExists != publicExists {
      throw SecureEnclaveKeyError(
        "incomplete SSH key/reference pair: \(keyFile) and \(publicFile) must either both exist or both be absent"
      )
    }
  }

  public func readPublicKey() throws -> OpenSSHPublicKeyLine {
    guard publicExists else {
      throw SecureEnclaveKeyError("public key not found: \(publicFile); run 'nix-secure-enclave-key setup' first")
    }
    return try OpenSSHPublicKeyLine(parsing: try String(contentsOfFile: publicFile, encoding: .utf8))
  }

  func writeStub(for publicKey: SecurityKeyPublicKey) throws {
    let manager = FileManager.default
    try manager.createDirectory(
      atPath: (keyFile as NSString).deletingLastPathComponent,
      withIntermediateDirectories: true
    )
    var written: [String] = []
    do {
      try write(SecurityKeyStub.encode(publicKey), to: keyFile, permissions: 0o600, written: &written)
      try write(publicKey.line + "\n", to: publicFile, permissions: 0o644, written: &written)
    } catch {
      for path in written {
        try? manager.removeItem(atPath: path)
      }
      throw error
    }
  }

  private func write(_ contents: String, to path: String, permissions: Int, written: inout [String]) throws {
    try Data(contents.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
    written.append(path)
    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
  }
}

public struct EnsureResult: Sendable {
  public let paths: KeyPaths
  public let label: String
  public let identityCreated: Bool
  public let stubCreated: Bool
  public let protection: Protection
}

public enum IdentityManager {
  /// Creates the Secure Enclave identity and SSH stub when either is missing,
  /// never replacing or deleting existing ones.
  public static func ensure(keyFile: String, label: String, protection: Protection) throws -> EnsureResult {
    guard !label.trimmingCharacters(in: .whitespaces).isEmpty else {
      throw SecureEnclaveKeyError("label must not be empty")
    }
    let paths = KeyPaths(keyFile)
    try paths.requireCompletePair()

    var identity = try EnclaveKeychain.identity(label: label)
    let identityCreated = identity == nil
    if identity == nil {
      identity = try create(label: label, protection: protection)
    }

    let stubCreated = !paths.keyExists
    if stubCreated, let identity {
      try paths.writeStub(for: identity.publicKey)
    }

    return EnsureResult(
      paths: paths,
      label: label,
      identityCreated: identityCreated,
      stubCreated: stubCreated,
      protection: protection
    )
  }

  static func create(label: String, protection: Protection) throws -> EnclaveIdentity {
    let result = try Command.run(
      SystemPath.scAuth,
      ["create-ctk-identity", "-l", label, "-k", "p-256-ne", "-t", protection.rawValue]
    )
    let output = try result.checkedOutput("sc_auth create-ctk-identity")

    // sc_auth can exit 0 without creating anything, so confirm the identity exists.
    guard let identity = try EnclaveKeychain.identity(label: label) else {
      let detail = [output, result.stderr].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      let message =
        "sc_auth create-ctk-identity exited successfully but did not create an SSH identity labeled \(label)"
      throw SecureEnclaveKeyError(detail.isEmpty ? message : "\(message): \(detail)")
    }
    return identity
  }
}

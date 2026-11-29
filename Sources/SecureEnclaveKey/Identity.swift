import Foundation

public enum Protection: String, CaseIterable, Sendable {
  case none
  case bio
}

public struct KeyPaths: Sendable {
  public let keyFile: String
  public let publicFile: String

  public init(_ keyFile: String) {
    let expanded = Home.expand(keyFile)
    self.keyFile = URL(fileURLWithPath: expanded).absoluteURL.path
    self.publicFile = self.keyFile + ".pub"
  }

  public var keyExists: Bool { Self.exists(keyFile) }
  public var publicExists: Bool { Self.exists(publicFile) }

  /// Counts a dangling symlink as present, as the exclusive create in `write` does.
  private static func exists(_ path: String) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: path)) != nil
  }

  public func requireCompletePair() throws {
    if keyExists != publicExists {
      throw SecureEnclaveKeyError(
        "incomplete SSH key/reference pair: \(keyFile) and \(publicFile) must either both exist or both be absent"
      )
    }
  }

  /// Git signs with the stub and ssh offers the `.pub`, so both must hold this identity's key;
  /// a path aliased through case folding or a link can otherwise reach another identity's file.
  public func requireHolds(_ publicKey: SecurityKeyPublicKey, label: String) throws {
    let readers: [(String, (String) throws -> Data?)] = [
      (keyFile, SecurityKeyStub.publicKeyBlob),
      (
        publicFile,
        { contents in
          let line = try OpenSSHPublicKeyLine(parsing: contents)
          return line.algorithm == SecurityKeyPublicKey.algorithm ? try line.blob : nil
        }
      ),
    ]
    for (path, read) in readers {
      guard try read(String(contentsOfFile: path, encoding: .utf8)) == publicKey.blob else {
        throw SecureEnclaveKeyError(
          "\(path) holds a different key than the identity labeled \(label); "
            + "point keyFile at a path of its own or move the existing files away")
      }
    }
  }

  public func readPublicKey() throws -> OpenSSHPublicKeyLine {
    guard publicExists else {
      throw SecureEnclaveKeyError("public key not found: \(publicFile); run 'secure-enclave-key setup' first")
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

  /// Creates `path` exclusively and records it as soon as it exists, so a write
  /// that fails afterwards is still rolled back and nothing else is replaced.
  private func write(_ contents: String, to path: String, permissions: mode_t, written: inout [String]) throws {
    let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, permissions)
    guard descriptor >= 0 else {
      throw SecureEnclaveKeyError("could not create \(path): \(String(cString: strerror(errno)))")
    }
    written.append(path)
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    guard fchmod(descriptor, permissions) == 0 else {
      throw SecureEnclaveKeyError("could not set permissions on \(path): \(String(cString: strerror(errno)))")
    }
    try handle.write(contentsOf: Data(contents.utf8))
    try handle.close()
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

    guard let identity else {
      throw SecureEnclaveKeyError("no Secure Enclave identity labeled \(label)")
    }
    let stubCreated = !paths.keyExists
    if stubCreated {
      try paths.writeStub(for: identity.publicKey)
    } else {
      try paths.requireHolds(identity.publicKey, label: label)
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

public enum Home {
  /// Honors `HOME` like git does; Foundation's tilde expansion ignores it, so a redirected
  /// home would send key and SSH files to the real one while Git config follows `HOME`.
  public static var directory: String {
    let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
    return URL(fileURLWithPath: home).standardizedFileURL.path
  }

  public static func expand(_ path: String) -> String {
    if path == "~" {
      return directory
    }
    if path.hasPrefix("~/") {
      return directory + path.dropFirst()
    }
    return NSString(string: path).expandingTildeInPath
  }
}

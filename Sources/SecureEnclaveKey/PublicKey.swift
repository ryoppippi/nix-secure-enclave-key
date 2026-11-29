import CryptoKit
import Foundation

/// A single-line OpenSSH public key of any algorithm.
public struct OpenSSHPublicKeyLine: Equatable, Sendable {
  public let line: String
  public let algorithm: String
  public let keyData: String

  public init(parsing contents: String) throws {
    let line = contents.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .first { !$0.isEmpty }
    let fields = line?.split(separator: " ", omittingEmptySubsequences: true) ?? []
    guard let line, fields.count >= 2 else {
      throw SecureEnclaveKeyError("public key file does not contain an SSH algorithm and key body")
    }
    self.line = line
    self.algorithm = String(fields[0])
    self.keyData = String(fields[1])
  }

  public var blob: Data {
    get throws {
      guard let blob = Data(base64Encoded: keyData) else {
        throw SecureEnclaveKeyError("public key body is not valid base64")
      }
      return blob
    }
  }

  /// The `SHA256:` fingerprint that `ssh-keygen -l` prints.
  public var fingerprint: String {
    get throws { SSHFingerprint.sha256(try blob) }
  }
}

public enum SSHFingerprint {
  public static func sha256(_ blob: Data) -> String {
    let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
    return "SHA256:" + digest.replacingOccurrences(of: "=", with: "")
  }
}

/// An OpenSSH `sk-ecdsa-sha2-nistp256@openssh.com` public key, the form Apple's
/// SSH provider exposes for CryptoTokenKit identities.
public struct SecurityKeyPublicKey: Equatable, Sendable {
  public static let algorithm = "sk-ecdsa-sha2-nistp256@openssh.com"
  public static let curve = "nistp256"
  public static let defaultApplication = "ssh:"

  /// Uncompressed X9.63 P-256 point.
  public let point: Data
  public let application: String

  public init(point: Data, application: String = SecurityKeyPublicKey.defaultApplication) throws {
    guard point.count == 65, point.first == 0x04 else {
      throw SecureEnclaveKeyError("Secure Enclave public key is not an uncompressed P-256 point")
    }
    guard !application.utf8.contains(0) else {
      throw SecureEnclaveKeyError("security-key application must not contain NUL")
    }
    self.point = point
    self.application = application
  }

  public init(blob: Data) throws {
    var reader = SSHReader(blob)
    guard try reader.text() == Self.algorithm else {
      throw SecureEnclaveKeyError("public key is not \(Self.algorithm)")
    }
    guard try reader.text() == Self.curve else {
      throw SecureEnclaveKeyError("public key curve is not \(Self.curve)")
    }
    let point = try reader.string()
    let application = try reader.text()
    guard reader.isAtEnd else {
      throw SecureEnclaveKeyError("public key has trailing data")
    }
    try self.init(point: point, application: application)
  }

  public var blob: Data {
    var writer = SSHWriter()
    writer.string(Self.algorithm)
    writer.string(Self.curve)
    writer.string(point)
    writer.string(application)
    return writer.data
  }

  public var line: String {
    "\(Self.algorithm) \(blob.base64EncodedString())"
  }

  public var fingerprint: String {
    SSHFingerprint.sha256(blob)
  }

  /// The key handle Apple's SSH provider stores in the stub: the SHA-1 of the
  /// public point, which is also the keychain's application label for the key.
  public var keyHandle: Data {
    Data(Insecure.SHA1.hash(data: point))
  }
}

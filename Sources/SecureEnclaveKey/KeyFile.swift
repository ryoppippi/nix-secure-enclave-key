import Foundation

/// The non-secret OpenSSH private-key stub that lets `ssh` find a Secure
/// Enclave identity through Apple's SecurityKeyProvider. It carries only the
/// public key and a key handle; the private key never leaves the Secure Enclave.
public enum SecurityKeyStub {
  static let label = "OPENSSH PRIVATE KEY"
  static let magic = Data("openssh-key-v1\0".utf8)
  static let flags: UInt8 = 0x21

  public static func encode(_ publicKey: SecurityKeyPublicKey) -> String {
    let checkInt = UInt32.random(in: .min ... .max)
    var secret = SSHWriter()
    secret.uint32(checkInt)
    secret.uint32(checkInt)
    secret.string(SecurityKeyPublicKey.algorithm)
    secret.string(SecurityKeyPublicKey.curve)
    secret.string(publicKey.point)
    secret.string(publicKey.application)
    secret.byte(flags)
    secret.string(publicKey.keyHandle)
    secret.string(Data())
    secret.string(publicKey.application)
    var padding: UInt8 = 1
    while secret.data.count % 8 != 0 {
      secret.byte(padding)
      padding += 1
    }

    var writer = SSHWriter()
    writer.raw(magic)
    writer.string("none")
    writer.string("none")
    writer.string(Data())
    writer.uint32(1)
    writer.string(publicKey.blob)
    writer.string(secret.data)
    return PEM.encode(writer.data, label: label)
  }

  /// Returns the public-key blob stored in an unencrypted OpenSSH private key.
  static func publicKeyBlob(_ contents: String) throws -> Data? {
    guard let data = PEM.decode(contents, label: label) else {
      return nil
    }
    var reader = SSHReader(data)
    guard try reader.raw(count: magic.count) == magic else {
      throw SecureEnclaveKeyError("OpenSSH private key has an unknown format")
    }
    guard try reader.text() == "none", try reader.text() == "none" else {
      throw SecureEnclaveKeyError("OpenSSH private key is encrypted")
    }
    _ = try reader.string()
    guard try reader.uint32() == 1 else {
      throw SecureEnclaveKeyError("OpenSSH private key must contain exactly one key")
    }
    let publicKey = try reader.string()
    let secret = try reader.string()
    guard reader.isAtEnd else {
      throw SecureEnclaveKeyError("OpenSSH private key has trailing data")
    }
    try validateSecret(secret, publicKey: try SecurityKeyPublicKey(blob: publicKey))
    return publicKey
  }

  /// Rejects stubs that ssh-keygen would refuse, so they never reach native signing.
  static func validateSecret(_ secret: Data, publicKey: SecurityKeyPublicKey) throws {
    var reader = SSHReader(secret)
    let malformed = SecureEnclaveKeyError("OpenSSH private key is not a valid security-key stub")
    guard secret.count % 8 == 0, try reader.uint32() == reader.uint32(),
      try reader.text() == SecurityKeyPublicKey.algorithm,
      try reader.text() == SecurityKeyPublicKey.curve,
      try reader.string() == publicKey.point,
      try reader.text() == publicKey.application
    else {
      throw malformed
    }
    _ = try reader.byte()
    guard try !reader.string().isEmpty else {
      throw malformed
    }
    _ = try reader.string()
    guard try !reader.string().contains(0) else {
      throw malformed
    }
    var expected: UInt8 = 1
    while !reader.isAtEnd {
      guard try reader.byte() == expected else {
        throw malformed
      }
      expected &+= 1
    }
  }
}

public enum KeyFile {
  /// Reads the public-key blob from an SSH stub or a single-line public key.
  public static func publicKeyBlob(contents: String) throws -> Data {
    if let blob = try SecurityKeyStub.publicKeyBlob(contents) {
      return blob
    }
    let line = try OpenSSHPublicKeyLine(parsing: contents)
    let blob = try line.blob
    var reader = SSHReader(blob)
    guard try reader.text() == line.algorithm else {
      throw SecureEnclaveKeyError("public key algorithm does not match its key body")
    }
    return blob
  }
}

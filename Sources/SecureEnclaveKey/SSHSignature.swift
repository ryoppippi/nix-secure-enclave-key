import CryptoKit
import Foundation

/// Produces OpenSSH `SSHSIG` signatures (PROTOCOL.sshsig) for
/// `sk-ecdsa-sha2-nistp256@openssh.com` keys, as `ssh-keygen -Y sign` does.
public enum SSHSignature {
  public enum HashAlgorithm: String, Sendable {
    case sha256
    case sha512

    func digest(_ data: Data) -> Data {
      switch self {
      case .sha256: Data(SHA256.hash(data: data))
      case .sha512: Data(SHA512.hash(data: data))
      }
    }
  }

  static let magic = Data("SSHSIG".utf8)
  static let label = "SSH SIGNATURE"
  // Apple's SSH provider reports user presence plus its resident-key bit and a
  // fixed counter; matching it keeps signatures identical in shape to ssh-keygen's.
  static let flags: UInt8 = 0x21
  static let counter: UInt32 = 1

  /// - Parameter sign: Returns a DER-encoded ECDSA P-256 signature over the
  ///   SHA-256 digest of its input.
  public static func armored(
    message: Data,
    namespace: String,
    publicKey: SecurityKeyPublicKey,
    hashAlgorithm: HashAlgorithm = .sha512,
    sign: (Data) throws -> Data
  ) throws -> String {
    var signedData = SSHWriter()
    signedData.raw(magic)
    signedData.string(namespace)
    signedData.string(Data())
    signedData.string(hashAlgorithm.rawValue)
    signedData.string(hashAlgorithm.digest(message))

    var authenticatorData = SSHWriter()
    authenticatorData.raw(Data(SHA256.hash(data: Data(publicKey.application.utf8))))
    authenticatorData.byte(flags)
    authenticatorData.uint32(counter)
    authenticatorData.raw(Data(SHA256.hash(data: signedData.data)))

    let der = try sign(authenticatorData.data)
    let raw: Data
    do {
      raw = try P256.Signing.ECDSASignature(derRepresentation: der).rawRepresentation
    } catch {
      throw SecureEnclaveKeyError("Secure Enclave returned a malformed ECDSA signature")
    }

    var ecdsa = SSHWriter()
    ecdsa.mpint(unsigned: raw.prefix(32))
    ecdsa.mpint(unsigned: raw.suffix(32))

    var signature = SSHWriter()
    signature.string(SecurityKeyPublicKey.algorithm)
    signature.string(ecdsa.data)
    signature.byte(flags)
    signature.uint32(counter)

    var blob = SSHWriter()
    blob.raw(magic)
    blob.uint32(1)
    blob.string(publicKey.blob)
    blob.string(namespace)
    blob.string(Data())
    blob.string(hashAlgorithm.rawValue)
    blob.string(signature.data)
    return PEM.encode(blob.data, label: label)
  }
}

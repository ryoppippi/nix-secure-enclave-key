import Foundation
import Security

/// A CryptoTokenKit identity created by `sc_auth create-ctk-identity`, whose
/// private key lives in the Secure Enclave.
public struct EnclaveIdentity {
  public let label: String
  public let publicKey: SecurityKeyPublicKey
  let privateKey: SecKey

  /// Signs `data` inside the Secure Enclave; `bio` identities prompt for Touch ID.
  public func sign(_ data: Data) throws -> Data {
    var error: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256, data as CFData, &error)
    else {
      let detail = error.map { CFErrorCopyDescription($0.takeRetainedValue()) as String } ?? "unknown error"
      throw SecureEnclaveKeyError("Secure Enclave signing failed for identity '\(label)': \(detail)")
    }
    return signature as Data
  }
}

public enum EnclaveKeychain {
  static let tokenPrefix = "com.apple.ctkcard"

  /// Every Secure Enclave identity whose key can be loaded.
  public static func identities() throws -> [EnclaveIdentity] {
    try entries().compactMap { try? load($0) }
  }

  /// Looks the label up before loading any key, so an identity whose key
  /// cannot be read is reported instead of being mistaken for a missing one.
  public static func identity(label: String) throws -> EnclaveIdentity? {
    let matches = try entries().filter { $0.label == label }
    guard matches.count <= 1 else {
      throw SecureEnclaveKeyError("multiple Secure Enclave identities matched label: \(label)")
    }
    return try matches.first.map(load)
  }

  public static func identity(matching publicKey: SecurityKeyPublicKey) throws -> EnclaveIdentity? {
    try identities().first { $0.publicKey.point == publicKey.point }
  }

  private static func entries() throws -> [(label: String, identity: SecIdentity)] {
    let query: [CFString: Any] = [
      kSecClass: kSecClassIdentity,
      kSecUseDataProtectionKeychain: true,
      kSecMatchLimit: kSecMatchLimitAll,
      kSecReturnRef: true,
      kSecReturnAttributes: true,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound {
      return []
    }
    guard status == errSecSuccess, let items = result as? [[String: Any]] else {
      let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
      throw SecureEnclaveKeyError("could not list CryptoTokenKit identities: \(detail)")
    }

    return items.compactMap { item in
      guard let token = item[kSecAttrTokenID as String] as? String, token.hasPrefix(tokenPrefix),
        let label = item[kSecAttrLabel as String] as? String,
        let reference = item[kSecValueRef as String],
        CFGetTypeID(reference as CFTypeRef) == SecIdentityGetTypeID()
      else {
        return nil
      }
      return (label, reference as! SecIdentity)
    }
  }

  private static func load(_ entry: (label: String, identity: SecIdentity)) throws -> EnclaveIdentity {
    var privateKey: SecKey?
    let status = SecIdentityCopyPrivateKey(entry.identity, &privateKey)
    guard status == errSecSuccess, let privateKey, let publicKey = SecKeyCopyPublicKey(privateKey),
      let attributes = SecKeyCopyAttributes(publicKey) as? [CFString: Any],
      attributes[kSecAttrKeyType] as? String == kSecAttrKeyTypeECSECPrimeRandom as String,
      let point = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
    else {
      throw SecureEnclaveKeyError("could not read the key of Secure Enclave identity '\(entry.label)'")
    }
    return EnclaveIdentity(
      label: entry.label, publicKey: try SecurityKeyPublicKey(point: point), privateKey: privateKey)
  }
}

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

  public static func identities() throws -> [EnclaveIdentity] {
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
      var privateKey: SecKey?
      let keyStatus = SecIdentityCopyPrivateKey(reference as! SecIdentity, &privateKey)
      guard keyStatus == errSecSuccess, let privateKey, let publicKey = SecKeyCopyPublicKey(privateKey),
        let attributes = SecKeyCopyAttributes(publicKey) as? [CFString: Any],
        attributes[kSecAttrKeyType] as? String == kSecAttrKeyTypeECSECPrimeRandom as String,
        let point = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
        let sshPublicKey = try? SecurityKeyPublicKey(point: point)
      else {
        return nil
      }
      return EnclaveIdentity(label: label, publicKey: sshPublicKey, privateKey: privateKey)
    }
  }

  public static func identity(label: String) throws -> EnclaveIdentity? {
    let matches = try identities().filter { $0.label == label }
    guard matches.count <= 1 else {
      throw SecureEnclaveKeyError("multiple Secure Enclave identities matched label: \(label)")
    }
    return matches.first
  }

  public static func identity(matching publicKey: SecurityKeyPublicKey) throws -> EnclaveIdentity? {
    try identities().first { $0.publicKey.point == publicKey.point }
  }
}

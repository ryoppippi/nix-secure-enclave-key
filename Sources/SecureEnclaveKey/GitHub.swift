import Foundation
import SystemConfiguration

public enum GitHubKeyType: String, Sendable {
  case signing
  case authentication

  var endpoint: String {
    switch self {
    case .signing: "/user/ssh_signing_keys"
    case .authentication: "/user/keys"
    }
  }
}

public enum GitHubRegistration: Equatable, Sendable {
  case added
  case skipped
  case prompted
}

public enum GitHubTitle {
  public static let defaultPrefix = "nix-secure-enclave-key"

  public static func normalize(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: " ", with: "-")
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "=", with: "")
  }

  public static func make(prefix: String, machineName: String, fingerprint: String) -> String {
    let resolvedPrefix =
      prefix.trimmingCharacters(in: .whitespaces).isEmpty ? defaultPrefix : normalize(prefix)
    let shortFingerprint = normalize(String(fingerprint.replacingOccurrences(of: "SHA256:", with: "").prefix(12)))
    var components = [resolvedPrefix, machineName, shortFingerprint]
    if !resolvedPrefix.hasSuffix(defaultPrefix) {
      components.append(defaultPrefix)
    }
    return components.filter { !$0.isEmpty }.joined(separator: "-")
  }

  public static func localMachineName() -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    let hostname =
      gethostname(&buffer, buffer.count) == 0
      ? String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) : ""
    let candidates = [SCDynamicStoreCopyLocalHostName(nil) as String? ?? "", hostname, "mac"]
    return candidates.map(normalize).first { !$0.isEmpty } ?? "mac"
  }
}

public enum GitHub {
  public static func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  public static func registrationPrompt(publicFile: String, type: GitHubKeyType, title: String) -> String {
    """
    Register this public key with GitHub:
    The private key lives in the Secure Enclave and cannot be exported or copied.
    gh ssh-key add \(shellQuote(publicFile)) --type \(type.rawValue) --title \(shellQuote(title))
    """
  }

  /// Whether a GitHub key entry (`{"key": "<algorithm> <base64>"}`) is `publicKey`.
  public static func matches(_ entry: Any, _ publicKey: OpenSSHPublicKeyLine) -> Bool {
    guard let remote = (entry as? [String: Any])?["key"] as? String else {
      return false
    }
    let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed == publicKey.keyData {
      return true
    }
    let fields = trimmed.split(separator: " ", omittingEmptySubsequences: true)
    return fields.count >= 2 && fields[0] == publicKey.algorithm && fields[1] == publicKey.keyData
  }

  /// Flattens `gh api --paginate --slurp` output (an array of pages).
  public static func keys(fromSlurpedPages data: Data) -> [Any]? {
    guard let pages = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
      return nil
    }
    return pages.flatMap { $0 as? [Any] ?? [] }
  }

  static func registeredKeys(gh: String, type: GitHubKeyType) -> [Any]? {
    guard let result = try? Command.run(gh, ["api", type.endpoint, "--paginate", "--slurp"]),
      result.exitCode == 0
    else {
      return nil
    }
    return keys(fromSlurpedPages: Data(result.stdout.utf8))
  }

  /// Registers the key unless GitHub already has it, printing the manual
  /// `gh ssh-key add` command whenever gh is unavailable or fails.
  public static func register(
    publicFile: String,
    publicKey: OpenSSHPublicKeyLine,
    type: GitHubKeyType,
    title: String
  ) -> GitHubRegistration {
    guard let gh = Command.find("gh"), let keys = registeredKeys(gh: gh, type: type) else {
      print(registrationPrompt(publicFile: publicFile, type: type, title: title))
      return .prompted
    }
    if keys.contains(where: { matches($0, publicKey) }) {
      print("GitHub already has this \(type.rawValue) key; skipped.")
      return .skipped
    }
    let added = try? Command.run(gh, ["ssh-key", "add", publicFile, "--type", type.rawValue, "--title", title])
    guard added?.exitCode == 0 else {
      print(registrationPrompt(publicFile: publicFile, type: type, title: title))
      return .prompted
    }
    print("Registered the public key as a GitHub \(type.rawValue) key.")
    return .added
  }
}

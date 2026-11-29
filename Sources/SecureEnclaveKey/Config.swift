import Foundation

/// The `apply` configuration, mirroring the Nix module's `programs.secure-enclave-key` options.
public struct Config: Decodable, Sendable, Equatable {
  public struct GitHubSettings: Decodable, Sendable, Equatable {
    public var autoAdd = false
    public var type = GitHubKeyKind.both
    public var title: String?

    public init() {}

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      autoAdd = try container.decodeIfPresent(Bool.self, forKey: .autoAdd) ?? false
      type = try container.decodeIfPresent(GitHubKeyKind.self, forKey: .type) ?? .both
      title = try container.decodeIfPresent(String.self, forKey: .title)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
      case autoAdd, type, title
    }
  }

  public struct Identity: Decodable, Sendable, Equatable {
    public var keyFile: String
    public var label: String?
    public var protection = Protection.none
    public var autoEnsure = true
    public var github = GitHubSettings()

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      keyFile = try container.decode(String.self, forKey: .keyFile)
      label = try container.decodeIfPresent(String.self, forKey: .label)
      protection = try container.decodeIfPresent(Protection.self, forKey: .protection) ?? .none
      autoEnsure = try container.decodeIfPresent(Bool.self, forKey: .autoEnsure) ?? true
      github = try container.decodeIfPresent(GitHubSettings.self, forKey: .github) ?? GitHubSettings()
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
      case keyFile, label, protection, autoEnsure, github
    }
  }

  public struct NamedIdentity: Sendable, Equatable {
    public let name: String
    public let identity: Identity

    /// Keep the old suffix: identities created before the rename carry it.
    public var label: String { identity.label ?? "\(name)-nix-secure-enclave-key" }
    public var paths: KeyPaths { KeyPaths(identity.keyFile) }
  }

  public var identities: [String: Identity]
  public var signingIdentity: String?
  public var signByDefault = true

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    identities = try container.decode([String: Identity].self, forKey: .identities)
    signingIdentity = try container.decodeIfPresent(String.self, forKey: .signingIdentity)
    signByDefault = try container.decodeIfPresent(Bool.self, forKey: .signByDefault) ?? true
  }

  enum CodingKeys: String, CodingKey, CaseIterable {
    case schema = "$schema"
    case identities, signingIdentity, signByDefault
  }

  /// Identities sorted by name, so every run acts and writes in the same order.
  public var namedIdentities: [NamedIdentity] {
    identities.keys.sorted().map { NamedIdentity(name: $0, identity: identities[$0]!) }
  }

  /// The identity Git signs with, or nil when Git signing is not configured.
  public var signing: NamedIdentity? {
    signingIdentity.map { NamedIdentity(name: $0, identity: identities[$0]!) }
  }

  public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
    let base =
      environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
      ?? Home.expand("~/.config")
    return "\(base)/secure-enclave-key/config.json"
  }

  public static func load(path: String) throws -> Config {
    let resolved = Home.expand(path)
    guard let data = FileManager.default.contents(atPath: resolved) else {
      throw SecureEnclaveKeyError("config not found: \(resolved)")
    }
    return try parse(data, source: resolved)
  }

  public static func parse(_ data: Data, source: String = "config") throws -> Config {
    let object: Any
    do {
      object = try JSONSerialization.jsonObject(with: data)
    } catch {
      throw SecureEnclaveKeyError("\(source) is not valid JSON: \(error.localizedDescription)")
    }
    try rejectUnknownKeys(object, source: source)

    let config: Config
    do {
      config = try JSONDecoder().decode(Config.self, from: data)
    } catch let error as DecodingError {
      throw SecureEnclaveKeyError("\(source): \(describe(error))")
    }
    guard !config.identities.isEmpty else {
      throw SecureEnclaveKeyError("\(source): identities must contain at least one identity")
    }
    if let name = config.signingIdentity, config.identities[name] == nil {
      throw SecureEnclaveKeyError("\(source): signingIdentity '\(name)' must name one of the configured identities")
    }
    var owners: [String: String] = [:]
    var labels: [String: String] = [:]
    for named in config.namedIdentities {
      guard Home.expand(named.identity.keyFile).hasPrefix("/") else {
        throw SecureEnclaveKeyError(
          "\(source): identities.\(named.name).keyFile must be absolute or start with ~ and a known user, "
            + "not relative to where apply runs")
      }
      // A label names the Secure Enclave key, so two identities with one label would share it.
      if let owner = labels.updateValue(named.name, forKey: named.label) {
        throw SecureEnclaveKeyError(
          "\(source): identities \(owner) and \(named.name) both use the label \(named.label)")
      }
      let keyFile = named.paths.keyFile
      do {
        _ = try SSHConfig.quote(keyFile)
      } catch let error as SecureEnclaveKeyError {
        throw SecureEnclaveKeyError("\(source): identities.\(named.name).keyFile: \(error.description)")
      }
      let file = URL(fileURLWithPath: keyFile).standardizedFileURL.path
      let written = [file, file + ".pub"].map { $0.lowercased() }
      if let output = SSHConfig.outputs.first(where: { output in
        let output = URL(fileURLWithPath: output).standardizedFileURL.path.lowercased()
        return written.contains { output == $0 || output.hasPrefix($0 + "/") || $0.hasPrefix(output + "/") }
      }) {
        throw SecureEnclaveKeyError("\(source): identities.\(named.name).keyFile must not overwrite \(output)")
      }
      if let owner = owners.updateValue(named.name, forKey: file) {
        throw SecureEnclaveKeyError(
          "\(source): identities \(owner) and \(named.name) both use \(keyFile); each identity needs its own keyFile")
      }
    }
    return config
  }

  /// JSONDecoder ignores unknown keys, which would let a misspelt option silently fall back to its default.
  static func rejectUnknownKeys(_ object: Any, source: String) throws {
    func check(_ value: Any, _ allowed: [String], _ path: String) throws -> [String: Any] {
      guard let dictionary = value as? [String: Any] else {
        throw SecureEnclaveKeyError("\(source): \(path) must be an object")
      }
      if let unknown = dictionary.keys.sorted().first(where: { !allowed.contains($0) }) {
        throw SecureEnclaveKeyError("\(source): unknown key '\(unknown)' in \(path)")
      }
      // decodeIfPresent reads null as absent, which would turn a null protection into the default.
      if let null = dictionary.keys.sorted().first(where: {
        dictionary[$0] is NSNull && !(path == "the top level" && $0 == CodingKeys.signingIdentity.rawValue)
      }) {
        throw SecureEnclaveKeyError("\(source): '\(null)' in \(path) must not be null")
      }
      return dictionary
    }
    let root = try check(object, CodingKeys.allCases.map(\.rawValue), "the top level")
    guard let identities = root["identities"] as? [String: Any] else {
      return
    }
    for (name, identity) in identities {
      let fields = try check(identity, Identity.CodingKeys.allCases.map(\.rawValue), "identities.\(name)")
      if let github = fields["github"] {
        _ = try check(github, GitHubSettings.CodingKeys.allCases.map(\.rawValue), "identities.\(name).github")
      }
    }
  }

  static func describe(_ error: DecodingError) -> String {
    func path(_ context: DecodingError.Context) -> String {
      context.codingPath.map(\.stringValue).joined(separator: ".")
    }
    switch error {
    case .keyNotFound(let key, let context):
      let parent = path(context)
      return "missing required key '\(key.stringValue)'\(parent.isEmpty ? "" : " in \(parent)")"
    case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
      return "\(path(context)): \(context.debugDescription)"
    @unknown default:
      return "\(error)"
    }
  }
}

public enum GitHubKeyKind: String, CaseIterable, Decodable, Sendable {
  case both
  case signing
  case authentication

  public var types: [GitHubKeyType] {
    switch self {
    case .both: [.signing, .authentication]
    case .signing: [.signing]
    case .authentication: [.authentication]
    }
  }
}

extension Protection: Decodable {}

public enum SSHConfig {
  /// Kept out of `config.d`, which an earlier `Include config.d/*` would load ahead of the user's rules.
  public static let includeTarget = "secure-enclave-key/config"
  public static let includeLine = "Include \(includeTarget)"

  public static var configPath: String { Home.expand("~/.ssh/config") }
  public static var snippetPath: String { Home.expand("~/.ssh/\(includeTarget)") }

  /// The files apply writes, which a keyFile must not name. macOS volumes ignore case by default.
  static var outputs: [String] { [configPath, snippetPath] }

  public static func snippet(identityFiles: [String]) throws -> String {
    try
      (["# Written by `secure-enclave-key apply`; edit the config file instead.", "Host *"]
      + identityFiles.map { "  IdentityFile \(try quote($0))" }
      + ["  SecurityKeyProvider \(SystemPath.securityKeyProvider)", ""])
      .joined(separator: "\n")
  }

  /// Characters ssh_config would read as syntax rather than as part of a literal path: quotes and
  /// backslashes as escaping, `%` and `${` as tokens, and a line break as the end of the directive.
  /// Rejecting them, instead of escaping them, keeps a value written for ssh's own syntax from
  /// silently turning into a different file name.
  static let unrepresentable = ["\"", "'", "\\", "%", "${"]

  /// Encodes a literal path as one ssh_config argument, quoting it when it holds whitespace or `#`.
  static func quote(_ path: String) throws -> String {
    guard !path.contains(where: \.isNewline) else {
      throw SecureEnclaveKeyError("\(path.debugDescription) contains a line break, which ends an SSH config directive")
    }
    if let found = unrepresentable.first(where: path.contains) {
      throw SecureEnclaveKeyError(
        "\(path) contains \(found.debugDescription), which SSH config reads as syntax; keyFile is a literal path")
    }
    return path.contains(where: { $0.isWhitespace || $0 == "#" }) ? "\"\(path)\"" : path
  }

  /// Returns `config` with the Include appended under `Match all`, or nil when it already includes
  /// the snippet for every host. Appending keeps the user's own host rules first, and ssh uses
  /// the first value it finds for most options.
  public static func addingInclude(to config: String) -> String? {
    var global = true
    for line in config.split(whereSeparator: \.isNewline) {
      let fields = line.split(whereSeparator: { $0.isWhitespace || $0 == "=" })
      let keyword = fields.first?.lowercased()
      if keyword == "host" || keyword == "match" {
        let arguments = fields.dropFirst().map { $0.lowercased() }
        global = arguments == (keyword == "host" ? ["*"] : ["all"])
      } else if global && fields.count == 2 && keyword == "include" && fields[1] == includeTarget {
        return nil
      }
    }
    let separator = config.isEmpty ? "" : config.hasSuffix("\n") ? "\n" : "\n\n"
    return "\(config)\(separator)Match all\n  \(includeLine)\n"
  }
}

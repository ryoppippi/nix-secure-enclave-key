import ArgumentParser
import Foundation
import SecureEnclaveKey

@main
struct SecureEnclaveKeyCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    // Name help after the command as invoked, so the `sek` alias reads naturally.
    commandName: URL(fileURLWithPath: CommandLine.arguments.first ?? "secure-enclave-key").lastPathComponent,
    abstract: "Secure Enclave-backed SSH and Git signing helper for macOS.",
    subcommands: [
      Setup.self, IdentityCommands.self, SSHCommands.self, Pub.self, CTK.self, GitHubCommands.self, Doctor.self,
    ]
  )
}

struct KeyFileOptions: ParsableArguments {
  @Option(help: "Non-secret SSH stub path; the public key is stored at `<path>.pub`.")
  var keyFile = "~/.ssh/id_enclave_key"

  var paths: KeyPaths { KeyPaths(keyFile) }
}

extension Protection: ExpressibleByArgument {}

struct EnsureOptions: ParsableArguments {
  @OptionGroup var keyFile: KeyFileOptions

  @Option(help: "CryptoTokenKit label used to find or create the identity.")
  // Keep the old name: identities created before the rename carry this label.
  var label = "nix-secure-enclave-key"

  @Option(help: "`none` skips biometric protection; `bio` requests it and may require Touch ID.")
  var protection = Protection.none

  func run() throws {
    let result = try IdentityManager.ensure(keyFile: keyFile.keyFile, label: label, protection: protection)
    print(
      result.identityCreated
        ? "Created Secure Enclave identity '\(result.label)'" : "Secure Enclave identity already exists")
    print(
      result.stubCreated
        ? "Created SSH stub at \(result.paths.keyFile)" : "SSH stub/reference already exists at \(result.paths.keyFile)"
    )
    if result.protection == .bio {
      print("The bio protection mode may require Touch ID when the key is used.")
    }
    print("Public key: \(result.paths.publicFile)")
  }
}

private let ensureAbstract =
  "Create the Secure Enclave identity and SSH stub if either is missing, without deleting either."

struct Setup: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: ensureAbstract)
  @OptionGroup var options: EnsureOptions
  func run() throws { try options.run() }
}

struct Ensure: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: ensureAbstract)
  @OptionGroup var options: EnsureOptions
  func run() throws { try options.run() }
}

struct IdentityCommands: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "identity",
    abstract: "Manage CryptoTokenKit identities.",
    subcommands: [Ensure.self, List.self]
  )

  struct List: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List CryptoTokenKit identities that are available to SSH.")
    func run() throws {
      let result = try Command.run(SystemPath.scAuth, ["list-ctk-identities", "-e", "b64"])
      print(try result.checkedOutput("sc_auth list-ctk-identities"))
    }
  }
}

struct SSHCommands: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "ssh",
    abstract: "Manage the SSH stub for a Secure Enclave identity.",
    subcommands: [Ensure.self]
  )
}

struct Pub: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Print the public SSH key, optionally copying it to the macOS clipboard.")

  @OptionGroup var keyFile: KeyFileOptions

  @Flag(help: "Copy the public key to the clipboard instead of printing it.")
  var copy = false

  func run() throws {
    let publicKey = try keyFile.paths.readPublicKey()
    guard copy else {
      print(publicKey.line)
      return
    }
    _ = try Command.run(SystemPath.pbcopy, [], input: Data((publicKey.line + "\n").utf8)).checkedOutput("pbcopy")
    print("Copied the public key to the clipboard.")
  }
}

struct CTK: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "ctk",
    abstract: "Manage certificates for CryptoTokenKit identities.",
    subcommands: [CSR.self, ImportCertificate.self]
  )

  struct CSR: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "csr",
      abstract: "Create a certificate signing request for a CryptoTokenKit identity.")

    @Argument(help: "Identity hash reported by `identity list`.")
    var identityHash: String

    @Argument(help: "File path where the certificate signing request is written.")
    var outputFile: String

    func run() throws {
      let result = try Command.run(
        SystemPath.scAuth, ["create-ctk-csr", "-h", identityHash, "-f", KeyPaths(outputFile).keyFile])
      print(try result.checkedOutput("sc_auth create-ctk-csr"))
    }
  }

  struct ImportCertificate: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "import-certificate",
      abstract: "Import a certificate for a CryptoTokenKit identity.")

    @Argument(help: "Certificate file to import into the CryptoTokenKit identity store.")
    var certificateFile: String

    func run() throws {
      let result = try Command.run(
        SystemPath.scAuth, ["import-ctk-certificate", "-f", KeyPaths(certificateFile).keyFile])
      print(try result.checkedOutput("sc_auth import-ctk-certificate"))
    }
  }
}

struct GitHubCommands: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "github",
    abstract: "Register the public key with GitHub.",
    subcommands: [Add.self]
  )

  enum KeyTypes: String, CaseIterable, ExpressibleByArgument {
    case both
    case signing
    case authentication

    var types: [GitHubKeyType] {
      switch self {
      case .both: [.signing, .authentication]
      case .signing: [.signing]
      case .authentication: [.authentication]
      }
    }
  }

  struct Add: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Register the public key with GitHub without exposing the Secure Enclave secret.")

    @Option(help: "GitHub key kind.")
    var type = KeyTypes.both

    @Option(
      help: "Explicit title for a newly registered GitHub key; an identity-specific title is generated when omitted.")
    var title = ""

    @Option(help: "Prefix for the generated title, usually the identity attribute name.")
    var titlePrefix = GitHubTitle.defaultPrefix

    @OptionGroup var keyFile: KeyFileOptions

    @Flag(help: "Print `gh ssh-key add` commands without contacting GitHub or writing a key.")
    var promptOnly = false

    func run() throws {
      let paths = keyFile.paths
      let publicKey = try paths.readPublicKey()
      let resolvedTitle =
        title.trimmingCharacters(in: .whitespaces).isEmpty
        ? GitHubTitle.make(
          prefix: titlePrefix,
          machineName: GitHubTitle.localMachineName(),
          fingerprint: try publicKey.fingerprint
        )
        : title

      for type in type.types {
        if promptOnly {
          print(GitHub.registrationPrompt(publicFile: paths.publicFile, type: type, title: resolvedTitle))
        } else {
          GitHub.register(publicFile: paths.publicFile, publicKey: publicKey, type: type, title: resolvedTitle)
        }
      }
    }
  }
}

struct Doctor: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Check macOS tools, the SSH provider, Secure Enclave identities, and the local SSH stub.")

  @OptionGroup var keyFile: KeyFileOptions

  func run() throws {
    func check(_ name: String, _ status: String, _ detail: String) {
      print("[\(status)] \(name): \(detail)")
    }
    func exists(_ path: String) -> String {
      FileManager.default.fileExists(atPath: path) ? "ok" : "missing"
    }

    let paths = keyFile.paths
    check("sc_auth", exists(SystemPath.scAuth), SystemPath.scAuth)
    check("ssh-keygen", exists(SystemPath.sshKeygen), SystemPath.sshKeygen)
    check("SecurityKeyProvider", exists(SystemPath.securityKeyProvider), SystemPath.securityKeyProvider)
    check("SSH stub/reference", exists(paths.keyFile), paths.keyFile)
    check("SSH public key", exists(paths.publicFile), paths.publicFile)

    do {
      let count = try EnclaveKeychain.identities().count
      check("Secure Enclave identities", count > 0 ? "ok" : "missing", "\(count) identities")
    } catch {
      check("Secure Enclave identities", "error", "\(error)")
    }

    if paths.keyExists != paths.publicExists {
      check("SSH key/reference pair", "error", "key and public files are incomplete")
    } else if paths.keyExists {
      check("SSH key/reference pair", "ok", "key and public files are present")
    } else {
      check("SSH key/reference pair", "missing", "run secure-enclave-key setup")
    }
  }
}

import Foundation
import SecureEnclaveKey

let defaultKeyFile = "~/.ssh/id_enclave_key"
let defaultLabel = "nix-secure-enclave-key"

let keyFileOption = Option(
  name: "key-file",
  value: defaultKeyFile,
  help: "Non-secret SSH stub path; the public key is stored at `<path>.pub`."
)
let ensureOptions = [
  keyFileOption,
  Option(name: "label", value: defaultLabel, help: "CryptoTokenKit label used to find or create the identity."),
  Option(
    name: "protection",
    value: "none",
    help: "`none` skips biometric protection; `bio` requests it and may require Touch ID."
  ),
]

let ensureSummary = "Create the Secure Enclave identity and SSH stub if either is missing, without deleting either."

let commands: [(spec: CommandSpec, run: (ParsedArguments) throws -> Void)] = [
  (CommandSpec(path: ["setup"], summary: ensureSummary, positionals: [], options: ensureOptions), runEnsure),
  (
    CommandSpec(path: ["identity", "ensure"], summary: ensureSummary, positionals: [], options: ensureOptions),
    runEnsure
  ),
  (CommandSpec(path: ["ssh", "ensure"], summary: ensureSummary, positionals: [], options: ensureOptions), runEnsure),
  (
    CommandSpec(
      path: ["identity", "list"],
      summary: "List CryptoTokenKit identities that are available to SSH.",
      positionals: [],
      options: []
    ),
    { _ in
      print(
        try Command.run(SystemPath.scAuth, ["list-ctk-identities", "-e", "b64"]).checkedOutput(
          "sc_auth list-ctk-identities"))
    }
  ),
  (
    CommandSpec(
      path: ["pub"],
      summary: "Print the public SSH key, optionally copying it to the macOS clipboard.",
      positionals: [],
      options: [
        keyFileOption,
        Option(name: "copy", value: nil, help: "Copy the public key to the clipboard instead of printing it."),
      ]
    ),
    runPub
  ),
  (
    CommandSpec(
      path: ["ctk", "csr"],
      summary: "Create a certificate signing request for a CryptoTokenKit identity.",
      positionals: [
        ("identity-hash", "Identity hash reported by `identity list`."),
        ("output-file", "File path where the certificate signing request is written."),
      ],
      options: []
    ),
    { arguments in
      let output = try Command.run(
        SystemPath.scAuth,
        ["create-ctk-csr", "-h", arguments.positionals[0], "-f", KeyPaths(arguments.positionals[1]).keyFile]
      )
      print(try output.checkedOutput("sc_auth create-ctk-csr"))
    }
  ),
  (
    CommandSpec(
      path: ["ctk", "import-certificate"],
      summary: "Import a certificate for a CryptoTokenKit identity.",
      positionals: [("certificate-file", "Certificate file to import into the CryptoTokenKit identity store.")],
      options: []
    ),
    { arguments in
      let output = try Command.run(
        SystemPath.scAuth,
        ["import-ctk-certificate", "-f", KeyPaths(arguments.positionals[0]).keyFile]
      )
      print(try output.checkedOutput("sc_auth import-ctk-certificate"))
    }
  ),
  (
    CommandSpec(
      path: ["github", "add"],
      summary: "Register the public key with GitHub without exposing the Secure Enclave secret.",
      positionals: [],
      options: [
        Option(name: "type", value: "both", help: "GitHub key kind: `signing`, `authentication`, or `both`."),
        Option(
          name: "title",
          value: "",
          help:
            "Explicit title for a newly registered GitHub key; an identity-specific title is generated when omitted."
        ),
        Option(
          name: "title-prefix",
          value: GitHubTitle.defaultPrefix,
          help: "Prefix for the generated title, usually the identity attribute name."
        ),
        keyFileOption,
        Option(
          name: "prompt-only",
          value: nil,
          help: "Print `gh ssh-key add` commands without contacting GitHub or writing a key."
        ),
      ]
    ),
    runGitHubAdd
  ),
  (
    CommandSpec(
      path: ["doctor"],
      summary: "Check macOS tools, the SSH provider, Secure Enclave identities, and the local SSH stub.",
      positionals: [],
      options: [keyFileOption]
    ),
    runDoctor
  ),
]

func runEnsure(_ arguments: ParsedArguments) throws {
  guard let protection = Protection(rawValue: arguments["protection"]) else {
    throw SecureEnclaveKeyError("protection must be either 'none' or 'bio', got '\(arguments["protection"])'")
  }
  let result = try IdentityManager.ensure(
    keyFile: arguments["key-file"], label: arguments["label"], protection: protection)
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

func runPub(_ arguments: ParsedArguments) throws {
  let publicKey = try KeyPaths(arguments["key-file"]).readPublicKey()
  if arguments.flags.contains("copy") {
    _ = try Command.run(SystemPath.pbcopy, [], input: Data((publicKey.line + "\n").utf8)).checkedOutput("pbcopy")
    print("Copied the public key to the clipboard.")
  } else {
    print(publicKey.line)
  }
}

func runGitHubAdd(_ arguments: ParsedArguments) throws {
  let types: [GitHubKeyType] =
    switch arguments["type"] {
    case "both": [.signing, .authentication]
    case "signing": [.signing]
    case "authentication": [.authentication]
    default: throw SecureEnclaveKeyError("type must be signing, authentication, or both")
    }
  let paths = KeyPaths(arguments["key-file"])
  let publicKey = try paths.readPublicKey()
  let explicitTitle = arguments["title"]
  let title =
    explicitTitle.trimmingCharacters(in: .whitespaces).isEmpty
    ? GitHubTitle.make(
      prefix: arguments["title-prefix"],
      machineName: GitHubTitle.localMachineName(),
      fingerprint: try publicKey.fingerprint
    )
    : explicitTitle

  for type in types {
    if arguments.flags.contains("prompt-only") {
      print(GitHub.registrationPrompt(publicFile: paths.publicFile, type: type, title: title))
    } else {
      _ = GitHub.register(publicFile: paths.publicFile, publicKey: publicKey, type: type, title: title)
    }
  }
}

func runDoctor(_ arguments: ParsedArguments) throws {
  func check(_ name: String, _ status: String, _ detail: String) {
    print("[\(status)] \(name): \(detail)")
  }
  func exists(_ path: String) -> String {
    FileManager.default.fileExists(atPath: path) ? "ok" : "missing"
  }

  let paths = KeyPaths(arguments["key-file"])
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
    check("SSH key/reference pair", "missing", "run nix-secure-enclave-key setup")
  }
}

func topLevelUsage(_ commands: [CommandSpec]) -> String {
  let width = commands.map { $0.path.joined(separator: " ").count }.max() ?? 0
  let lines = commands.map { command in
    let name = command.path.joined(separator: " ")
    return "  \(name.padding(toLength: width, withPad: " ", startingAt: 0))  \(command.summary)"
  }
  return
    (["Usage: nix-secure-enclave-key <command> [options]", "", "Commands:"] + lines
    + ["", "Run 'nix-secure-enclave-key <command> --help' for command details."]).joined(separator: "\n")
}

let arguments = CommandLine.arguments.dropFirst()
let match =
  commands
  .filter { arguments.starts(with: $0.spec.path) }
  .max { $0.spec.path.count < $1.spec.path.count }

guard let match else {
  let wantsHelp = arguments.isEmpty || arguments.first == "-h" || arguments.first == "--help"
  if wantsHelp {
    print(topLevelUsage(commands.map(\.spec)))
    exit(0)
  }
  print(topLevelUsage(commands.map(\.spec)), to: &standardError)
  exit(2)
}

do {
  try match.run(try match.spec.parse(arguments.dropFirst(match.spec.path.count)))
} catch HelpRequested.command(let spec) {
  print(spec.usage)
} catch {
  print("Error: \(error)", to: &standardError)
  exit(1)
}

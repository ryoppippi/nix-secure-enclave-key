import Foundation
import SecureEnclaveKey

/// The subset of `ssh-keygen -Y sign` that Git uses:
/// `-Y sign -n <namespace> -f <key file> [-U] [-O hashalg=…] [-q] [file …]`.
struct SignRequest {
  var namespace: String?
  var keyFile: String?
  var hashAlgorithm = SSHSignature.HashAlgorithm.sha512
  var files: [String] = []

  /// Returns nil for anything else, which is handed to ssh-keygen unchanged.
  init?(_ arguments: [String]) {
    var mode: String?
    var remaining = arguments[...]
    while let argument = remaining.popFirst() {
      switch argument {
      case "-Y": mode = remaining.popFirst()
      case "-n": namespace = remaining.popFirst()
      case "-f": keyFile = remaining.popFirst()
      case "-O":
        guard let value = remaining.popFirst(), value.hasPrefix("hashalg="),
          let algorithm = SSHSignature.HashAlgorithm(rawValue: String(value.dropFirst("hashalg=".count)))
        else {
          return nil
        }
        hashAlgorithm = algorithm
      case "-U", "-q": continue
      case let option where option.hasPrefix("-") && option != "-": return nil
      default: files.append(argument)
      }
    }
    guard mode == "sign", namespace?.isEmpty == false, keyFile != nil else {
      return nil
    }
  }
}

func execSSHKeygen(_ arguments: [String]) -> Never {
  setenv("SSH_SK_PROVIDER", SystemPath.securityKeyProvider, 1)
  let argv = ([SystemPath.sshKeygen] + arguments).map { strdup($0) } + [nil]
  execv(SystemPath.sshKeygen, argv)
  print("Error: could not run \(SystemPath.sshKeygen): \(String(cString: strerror(errno)))", to: &standardError)
  exit(1)
}

/// Finds the Secure Enclave identity behind a key file, or nil when ssh-keygen
/// should sign instead: an ordinary key, a security key held elsewhere (such as
/// a forwarded agent), or a keychain that cannot be queried.
func enclaveIdentity(keyFile: String) -> EnclaveIdentity? {
  guard let contents = try? String(contentsOfFile: keyFile, encoding: .utf8),
    let blob = try? KeyFile.publicKeyBlob(contents: contents),
    let publicKey = try? SecurityKeyPublicKey(blob: blob)
  else {
    return nil
  }
  return try? EnclaveKeychain.identity(matching: publicKey)
}

func sign(_ request: SignRequest, with identity: EnclaveIdentity) throws {
  func signature(for message: Data) throws -> String {
    try SSHSignature.armored(
      message: message,
      namespace: request.namespace!,
      publicKey: identity.publicKey,
      hashAlgorithm: request.hashAlgorithm,
      sign: identity.sign
    )
  }

  let files = request.files.isEmpty ? ["-"] : request.files
  for file in files {
    if file == "-" {
      let message = FileHandle.standardInput.readDataToEndOfFile()
      FileHandle.standardOutput.write(Data(try signature(for: message).utf8))
      continue
    }
    let message = try Data(contentsOf: URL(fileURLWithPath: file))
    let signatureFile = file + ".sig"
    guard !FileManager.default.fileExists(atPath: signatureFile) else {
      throw SecureEnclaveKeyError("\(signatureFile) already exists")
    }
    try Data(try signature(for: message).utf8).write(
      to: URL(fileURLWithPath: signatureFile), options: .withoutOverwriting)
  }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let request = SignRequest(arguments) else {
  execSSHKeygen(arguments)
}

do {
  guard let identity = enclaveIdentity(keyFile: request.keyFile!) else {
    execSSHKeygen(arguments)
  }
  try sign(request, with: identity)
} catch {
  print("Error: \(error)", to: &standardError)
  exit(1)
}

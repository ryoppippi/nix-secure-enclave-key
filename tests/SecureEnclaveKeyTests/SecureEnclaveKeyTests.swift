import CryptoKit
import Foundation
import SecureEnclaveKey
import Testing

let softwareKey = try! P256.Signing.PrivateKey(rawRepresentation: Data(repeating: 0x42, count: 32))
let publicKey = try! SecurityKeyPublicKey(point: softwareKey.publicKey.x963Representation)

func sshKeygen() throws -> String {
  try #require(
    Command.find("ssh-keygen")
      ?? (FileManager.default.isExecutableFile(atPath: SystemPath.sshKeygen) ? SystemPath.sshKeygen : nil))
}

func temporaryDirectory() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

@Test func mpintAddsSignPaddingAndTrimsLeadingZeros() {
  var writer = SSHWriter()
  writer.mpint(unsigned: Data([0x00, 0x00, 0x80, 0x01]))
  writer.mpint(unsigned: Data([0x00, 0x7f]))
  #expect(writer.data == Data([0, 0, 0, 3, 0x00, 0x80, 0x01, 0, 0, 0, 1, 0x7f]))
}

@Test func securityKeyPublicKeyRoundTrips() throws {
  #expect(try SecurityKeyPublicKey(blob: publicKey.blob) == publicKey)
  let line = try OpenSSHPublicKeyLine(parsing: "\n  \(publicKey.line) comment\n")
  #expect(line.algorithm == SecurityKeyPublicKey.algorithm)
  #expect(try line.blob == publicKey.blob)
  #expect(try line.fingerprint == publicKey.fingerprint)
}

@Test func rejectsKeysThatAreNotSecurityKeys() throws {
  let fixture = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINO3Q/S+Rdt+ETNOs0BgQ5V1QH3l9CFcxpnZPvTQ4pj5"
  #expect(throws: SecureEnclaveKeyError.self) {
    try SecurityKeyPublicKey(blob: try OpenSSHPublicKeyLine(parsing: fixture).blob)
  }
}

@Test func fingerprintMatchesSSHKeygen() throws {
  let directory = try temporaryDirectory()
  let file = directory.appendingPathComponent("key.pub")
  try (publicKey.line + "\n").write(to: file, atomically: true, encoding: .utf8)
  let output = try Command.run(try sshKeygen(), ["-lf", file.path]).checkedOutput("ssh-keygen -lf")
  #expect(output.contains(publicKey.fingerprint))
}

@Test func stubIsReadableBySSHKeygen() throws {
  let stub = SecurityKeyStub.encode(publicKey)
  #expect(try KeyFile.publicKeyBlob(contents: stub) == publicKey.blob)
  #expect(try KeyFile.publicKeyBlob(contents: publicKey.line) == publicKey.blob)
  #expect(throws: SecureEnclaveKeyError.self) {
    try KeyFile.publicKeyBlob(contents: "ssh-ed25519 \(publicKey.blob.base64EncodedString())")
  }

  let directory = try temporaryDirectory()
  let file = directory.appendingPathComponent("stub")
  try stub.write(to: file, atomically: true, encoding: .utf8)
  try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  let output = try Command.run(try sshKeygen(), ["-y", "-f", file.path]).checkedOutput("ssh-keygen -y")
  #expect(output.hasPrefix(publicKey.line))
}

@Test func rejectsEncryptedAndTruncatedStubs() throws {
  let stub = SecurityKeyStub.encode(publicKey)
  let lines = stub.split(separator: "\n").map(String.init)
  let data = try #require(Data(base64Encoded: lines.dropFirst().dropLast().joined()))
  let encrypted =
    Data("openssh-key-v1\0".utf8) + Data([0, 0, 0, 10]) + Data("aes256-ctr".utf8)
    + data.dropFirst(15 + 8)
  let truncated = data.prefix(data.count - 20)
  let secretStart = data.count - 176
  var mismatchedCheck = data
  mismatchedCheck[secretStart] ^= 0xff
  let emptySecret = data.prefix(secretStart - 4) + Data([0, 0, 0, 0])
  for variant in [encrypted, truncated, mismatchedCheck, emptySecret] {
    let armored =
      "-----BEGIN OPENSSH PRIVATE KEY-----\n\(variant.base64EncodedString())\n-----END OPENSSH PRIVATE KEY-----\n"
    #expect(throws: SecureEnclaveKeyError.self) { try KeyFile.publicKeyBlob(contents: armored) }
  }
}

@Test(arguments: [SSHSignature.HashAlgorithm.sha512, .sha256])
func signatureVerifiesWithSSHKeygen(hashAlgorithm: SSHSignature.HashAlgorithm) throws {
  let message = Data("Secure Enclave signing test\n".utf8)
  let armored = try SSHSignature.armored(
    message: message,
    namespace: "git",
    publicKey: publicKey,
    hashAlgorithm: hashAlgorithm
  ) { try softwareKey.signature(for: $0).derRepresentation }

  let directory = try temporaryDirectory()
  let signatureFile = directory.appendingPathComponent("message.sig")
  let allowedSigners = directory.appendingPathComponent("allowed_signers")
  try armored.write(to: signatureFile, atomically: true, encoding: .utf8)
  try "test@example.com \(publicKey.line)\n".write(to: allowedSigners, atomically: true, encoding: .utf8)

  let verify = [
    "-Y", "verify", "-f", allowedSigners.path, "-I", "test@example.com", "-n", "git", "-s", signatureFile.path,
  ]
  let good = try Command.run(try sshKeygen(), verify, input: message)
  #expect(good.exitCode == 0, "\(good.stderr)")

  let tampered = try Command.run(try sshKeygen(), verify, input: Data("tampered".utf8))
  #expect(tampered.exitCode != 0)

  let wrongNamespace = try Command.run(
    try sshKeygen(),
    ["-Y", "check-novalidate", "-n", "file", "-s", signatureFile.path],
    input: message
  )
  #expect(wrongNamespace.exitCode != 0)
}

@Test func githubTitleFollowsPrefixRules() {
  let fingerprint = "SHA256:Pj3WHpp0fZile3LoPyOy0c8VbDvDIkzcl8ZWGRf7B1g"
  #expect(
    GitHubTitle.make(prefix: "", machineName: "studio", fingerprint: fingerprint)
      == "nix-secure-enclave-key-studio-Pj3WHpp0fZil"
  )
  #expect(
    GitHubTitle.make(prefix: "git signing", machineName: "studio", fingerprint: fingerprint)
      == "git-signing-studio-Pj3WHpp0fZil-nix-secure-enclave-key"
  )
  #expect(GitHubTitle.normalize(" a/b:c+d=e ") == "a-b-c-de")
}

@Test func githubKeyMatchingAcceptsBareAndFullKeys() throws {
  let line = try OpenSSHPublicKeyLine(parsing: publicKey.line)
  #expect(GitHub.matches(["key": line.keyData], line))
  #expect(GitHub.matches(["key": "\(line.line) title"], line))
  #expect(!GitHub.matches(["key": "ssh-ed25519 \(line.keyData)"], line))
  #expect(!GitHub.matches(["id": 1], line))

  let pages = Data(#"[[{"key":"a"}],[{"key":"b"},{"key":"c"}],[]]"#.utf8)
  #expect(GitHub.keys(fromSlurpedPages: pages)?.count == 3)
  #expect(GitHub.keys(fromSlurpedPages: Data("{}".utf8)) == nil)
}

@Test func shellQuoteEscapesSingleQuotes() {
  #expect(GitHub.shellQuote("it's") == #"'it'\''s'"#)
}

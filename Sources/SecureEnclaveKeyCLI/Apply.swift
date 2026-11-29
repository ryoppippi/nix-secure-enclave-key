import ArgumentParser
import Foundation
import SecureEnclaveKey

struct Apply: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Create the configured identities and set up SSH, Git signing, and GitHub from the config file.",
    discussion: "Reads \(Config.defaultPath()) unless --config is given; see config-schema.json for its format."
  )

  @Option(help: "Config file to apply.")
  var config = Config.defaultPath()

  @Flag(help: "Print what would change without creating keys or writing any file.")
  var dryRun = false

  func run() throws {
    let config = try Config.load(path: config)
    let signing = config.signing
    let signer = try signing.map { _ in try Self.signer() }
    let identities = config.namedIdentities

    for named in identities where named.identity.autoEnsure {
      if dryRun {
        print("Would ensure identity '\(named.label)' with its SSH stub at \(named.paths.keyFile)")
      } else {
        try EnsureOptions.report(
          IdentityManager.ensure(
            keyFile: named.identity.keyFile, label: named.label, protection: named.identity.protection))
      }
    }

    try applySSH(identityFiles: identities.map(\.paths.keyFile))
    if let signing, let signer {
      try applyGit(signingKey: signing.paths.keyFile, signByDefault: config.signByDefault, signer: signer)
    }

    for named in identities where named.identity.github.autoAdd {
      let github = named.identity.github
      if dryRun && !named.paths.publicExists {
        print("Would register \(named.paths.publicFile) with GitHub as \(github.type.rawValue) once it is created")
        continue
      }
      let publicKey = try named.paths.readPublicKey()
      let fingerprint = try publicKey.fingerprint
      let title =
        github.title
        ?? GitHubTitle.make(prefix: named.name, machineName: GitHubTitle.localMachineName(), fingerprint: fingerprint)
      for type in github.type.types {
        if dryRun {
          print(GitHub.registrationPrompt(publicFile: named.paths.publicFile, type: type, title: title))
        } else {
          GitHub.register(publicFile: named.paths.publicFile, publicKey: publicKey, type: type, title: title)
        }
      }
    }
  }

  private func applySSH(identityFiles: [String]) throws {
    let directory = Home.expand("~/.ssh")
    let snippetPath = "\(directory)/\(SSHConfig.includeTarget)"
    let configPath = "\(directory)/config"
    let snippet = try SSHConfig.snippet(identityFiles: identityFiles)
    let manager = FileManager.default

    if (try? String(contentsOfFile: snippetPath, encoding: .utf8)) != snippet {
      if dryRun {
        print("Would write \(snippetPath)")
      } else {
        try manager.createDirectory(
          atPath: (snippetPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700])
        try write(snippet, to: snippetPath)
        print("Wrote \(snippetPath)")
      }
    }

    if let destination = try? manager.destinationOfSymbolicLink(atPath: configPath) {
      let linked = try? String(contentsOfFile: configPath, encoding: .utf8)
      if linked.map({ SSHConfig.addingInclude(to: $0) != nil }) ?? true {
        print(
          "\(configPath) links to \(destination), so add 'Match all' and '\(SSHConfig.includeLine)' at its end yourself."
        )
      }
      return
    }
    let existing = manager.fileExists(atPath: configPath) ? try String(contentsOfFile: configPath, encoding: .utf8) : ""
    guard let updated = SSHConfig.addingInclude(to: existing) else {
      return
    }
    if dryRun {
      print("Would add '\(SSHConfig.includeLine)' to \(configPath)")
    } else {
      try write(updated, to: configPath)
      print("Added '\(SSHConfig.includeLine)' to \(configPath)")
    }
  }

  private func write(_ contents: String, to path: String) throws {
    let manager = FileManager.default
    try contents.write(toFile: path, atomically: true, encoding: .utf8)
    try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
  }

  private func applyGit(signingKey: String, signByDefault: Bool, signer: String) throws {
    let git = Command.find("git") ?? "/usr/bin/git"
    let sign = signByDefault ? "true" : "false"
    let settings = [
      ("gpg.format", "ssh"),
      ("user.signingkey", signingKey),
      ("gpg.ssh.program", signer),
      ("commit.gpgsign", sign),
      ("tag.gpgsign", sign),
    ]
    for (key, value) in settings {
      let current = try? Command.run(git, ["config", "--global", "--get", key])
      if current?.exitCode == 0, current?.stdout.trimmingCharacters(in: .newlines) == value {
        continue
      }
      if dryRun {
        print("Would set git config --global \(key) \(value)")
      } else {
        _ = try Command.run(git, ["config", "--global", key, value]).checkedOutput("git config --global \(key)")
        print("Set git config --global \(key) \(value)")
      }
    }
  }

  /// Finds the Git signer next to this command as invoked, without following symlinks, so the path
  /// stays valid across upgrades: Homebrew and Nix profiles link versioned files from a stable bin.
  static func signer() throws -> String {
    let name = "secure-enclave-key-git-sign"
    let invoked = CommandLine.arguments.first ?? ""
    let command = invoked.contains("/") ? invoked : Command.find(invoked)
    let sibling = command.map { "\((absolute($0) as NSString).deletingLastPathComponent)/\(name)" }
    guard
      let path = sibling.flatMap({ FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil })
        ?? Command.find(name).map(absolute)
    else {
      throw SecureEnclaveKeyError("cannot find \(name) next to \(invoked) or on PATH")
    }
    if path.hasPrefix("/nix/store/") {
      throw SecureEnclaveKeyError(
        "apply would point Git at \(path), which Nix garbage collection removes; install the package "
          + "(for example `nix profile install github:x-ryoppippi/secure-enclave-key`) and run apply from there")
    }
    return path
  }

  /// Anchors a relative path at the working directory and drops `.` segments, keeping `..` and
  /// symlinks as they are: Git would resolve a relative program from each repository it signs in.
  static func absolute(_ path: String) -> String {
    let anchored = path.hasPrefix("/") ? path : "\(FileManager.default.currentDirectoryPath)/\(path)"
    return "/" + anchored.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
  }
}

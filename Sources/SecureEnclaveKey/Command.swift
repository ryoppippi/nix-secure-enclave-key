import Foundation

public enum SystemPath {
  public static let scAuth = "/usr/sbin/sc_auth"
  public static let sshKeygen = "/usr/bin/ssh-keygen"
  public static let securityKeyProvider = "/usr/lib/ssh-keychain.dylib"
  public static let pbcopy = "/usr/bin/pbcopy"
}

public struct CommandResult: Sendable {
  public let exitCode: Int32
  public let stdout: String
  public let stderr: String

  /// Returns stdout, or throws with stderr when the command failed.
  public func checkedOutput(_ operation: String) throws -> String {
    guard exitCode == 0 else {
      let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
      throw SecureEnclaveKeyError(
        detail.isEmpty ? "\(operation) failed with exit code \(exitCode)" : "\(operation) failed: \(detail)"
      )
    }
    return stdout
  }
}

public enum Command {
  public static func run(_ executable: String, _ arguments: [String], input: Data? = nil) throws -> CommandResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let stdout = Pipe()
    let stderr = Pipe()
    let stdin = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = input == nil ? FileHandle.nullDevice : stdin
    do {
      try process.run()
    } catch {
      throw SecureEnclaveKeyError("could not run \(executable): \(error.localizedDescription)")
    }
    if let input {
      stdin.fileHandleForWriting.write(input)
      try? stdin.fileHandleForWriting.close()
    }

    // Drain stderr concurrently so a chatty command cannot block on a full pipe.
    // A dedicated thread, not a GCD queue: callers block here, and a width-limited
    // global queue may never run the reader when every worker is a blocked caller.
    let errorBox = DataBox()
    let finished = DispatchSemaphore(value: 0)
    Thread {
      errorBox.data = stderr.fileHandleForReading.readDataToEndOfFile()
      finished.signal()
    }.start()
    let output = stdout.fileHandleForReading.readDataToEndOfFile()
    finished.wait()
    process.waitUntilExit()

    return CommandResult(
      exitCode: process.terminationStatus,
      stdout: String(decoding: output, as: UTF8.self),
      stderr: String(decoding: errorBox.data, as: UTF8.self)
    )
  }

  /// Finds an executable on `PATH`.
  public static func find(_ name: String) -> String? {
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    return path.split(separator: ":").map { "\($0)/\(name)" }.first {
      FileManager.default.isExecutableFile(atPath: $0)
    }
  }
}

private final class DataBox: @unchecked Sendable {
  var data = Data()
}

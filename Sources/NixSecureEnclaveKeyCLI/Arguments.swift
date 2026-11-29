import SecureEnclaveKey

struct Option {
  let name: String
  let value: String?
  let help: String

  var isFlag: Bool { value == nil }
}

struct CommandSpec {
  let path: [String]
  let summary: String
  let positionals: [(name: String, help: String)]
  let options: [Option]

  var usage: String {
    var lines = ["Usage: nix-secure-enclave-key \(path.joined(separator: " "))"]
    lines[0] += positionals.map { " <\($0.name)>" }.joined()
    if !options.isEmpty {
      lines[0] += " [options]"
    }
    lines.append("")
    lines.append(summary)
    if !positionals.isEmpty {
      lines.append("")
      lines.append("Arguments:")
      lines += positionals.map { "  <\($0.name)>  \($0.help)" }
    }
    if !options.isEmpty {
      lines.append("")
      lines.append("Options:")
      lines += options.map { option in
        let flag = option.isFlag ? "--\(option.name)" : "--\(option.name) <value>"
        let fallback = option.value.map { $0.isEmpty ? "" : " (default: \($0))" } ?? ""
        return "  \(flag)  \(option.help)\(fallback)"
      }
    }
    lines.append("  -h, --help  Show this help.")
    return lines.joined(separator: "\n")
  }
}

struct ParsedArguments {
  var values: [String: String] = [:]
  var flags: Set<String> = []
  var positionals: [String] = []

  subscript(_ name: String) -> String { values[name] ?? "" }
}

enum HelpRequested: Error {
  case command(CommandSpec)
}

extension CommandSpec {
  func parse(_ arguments: ArraySlice<String>) throws -> ParsedArguments {
    var parsed = ParsedArguments()
    for option in options {
      if let value = option.value {
        parsed.values[option.name] = value
      }
    }

    var remaining = arguments[...]
    while let argument = remaining.popFirst() {
      if argument == "-h" || argument == "--help" {
        throw HelpRequested.command(self)
      }
      guard argument.hasPrefix("--"), argument.count > 2 else {
        parsed.positionals.append(argument)
        continue
      }
      let body = argument.dropFirst(2)
      let name = String(body.prefix { $0 != "=" })
      let inline = body.contains("=") ? String(body.drop { $0 != "=" }.dropFirst()) : nil
      guard let option = options.first(where: { $0.name == name }) else {
        throw SecureEnclaveKeyError("unknown option --\(name) for '\(path.joined(separator: " "))'")
      }
      if option.isFlag {
        guard inline == nil else {
          throw SecureEnclaveKeyError("--\(name) does not take a value")
        }
        parsed.flags.insert(name)
      } else if let inline {
        parsed.values[name] = inline
      } else if let value = remaining.popFirst() {
        parsed.values[name] = value
      } else {
        throw SecureEnclaveKeyError("--\(name) requires a value")
      }
    }

    guard parsed.positionals.count == positionals.count else {
      throw SecureEnclaveKeyError(
        "'\(path.joined(separator: " "))' expects \(positionals.count) argument(s), got \(parsed.positionals.count)\n\n\(usage)"
      )
    }
    return parsed
  }
}

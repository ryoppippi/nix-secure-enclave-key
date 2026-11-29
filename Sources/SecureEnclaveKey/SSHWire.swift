import Foundation

/// Encodes values in the SSH wire format (RFC 4251 section 5).
public struct SSHWriter {
  public private(set) var data = Data()

  public init() {}

  public mutating func raw(_ bytes: Data) {
    data.append(bytes)
  }

  public mutating func byte(_ value: UInt8) {
    data.append(value)
  }

  public mutating func uint32(_ value: UInt32) {
    withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
  }

  public mutating func string(_ bytes: Data) {
    uint32(UInt32(bytes.count))
    data.append(bytes)
  }

  public mutating func string(_ text: String) {
    string(Data(text.utf8))
  }

  /// Writes an unsigned big-endian integer as an SSH mpint.
  public mutating func mpint(unsigned bytes: Data) {
    var trimmed = Data(bytes.drop(while: { $0 == 0 }))
    if let first = trimmed.first, first & 0x80 != 0 {
      trimmed.insert(0, at: 0)
    }
    string(trimmed)
  }
}

public struct SSHReader {
  private let data: Data
  private var offset: Int

  public init(_ data: Data) {
    self.data = Data(data)
    self.offset = 0
  }

  public var isAtEnd: Bool { offset >= data.count }

  public mutating func raw(count: Int) throws -> Data {
    guard count >= 0, data.count - offset >= count else {
      throw SecureEnclaveKeyError("unexpected end of SSH data")
    }
    defer { offset += count }
    return data.subdata(in: offset..<(offset + count))
  }

  public mutating func byte() throws -> UInt8 {
    try raw(count: 1)[0]
  }

  public mutating func uint32() throws -> UInt32 {
    try raw(count: 4).reduce(0) { ($0 << 8) | UInt32($1) }
  }

  public mutating func string() throws -> Data {
    try raw(count: Int(try uint32()))
  }

  public mutating func text() throws -> String {
    guard let value = String(data: try string(), encoding: .utf8) else {
      throw SecureEnclaveKeyError("SSH string is not valid UTF-8")
    }
    return value
  }
}

enum PEM {
  static func encode(_ data: Data, label: String) -> String {
    let encoded = data.base64EncodedString()
    var lines = ["-----BEGIN \(label)-----"]
    var start = encoded.startIndex
    while start < encoded.endIndex {
      let end = encoded.index(start, offsetBy: 70, limitedBy: encoded.endIndex) ?? encoded.endIndex
      lines.append(String(encoded[start..<end]))
      start = end
    }
    lines.append("-----END \(label)-----")
    return lines.joined(separator: "\n") + "\n"
  }

  static func decode(_ text: String, label: String) -> Data? {
    let begin = "-----BEGIN \(label)-----"
    let end = "-----END \(label)-----"
    let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let first = lines.firstIndex(of: begin), let last = lines.firstIndex(of: end), first < last else {
      return nil
    }
    return Data(base64Encoded: lines[(first + 1)..<last].joined())
  }
}

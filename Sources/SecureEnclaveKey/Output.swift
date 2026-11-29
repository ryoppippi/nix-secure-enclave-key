import Foundation

public struct FileHandleOutputStream: TextOutputStream {
  let handle: FileHandle

  public mutating func write(_ string: String) {
    handle.write(Data(string.utf8))
  }
}

nonisolated(unsafe) public var standardError = FileHandleOutputStream(handle: .standardError)

import Foundation

enum GLBContainer {
    static func isValidHeader(_ header: Data, fileSize: Int) -> Bool {
        guard header.count == 12, fileSize > 20 else { return false }
        let bytes = [UInt8](header)
        guard Array(bytes.prefix(8)) == [0x67, 0x6C, 0x54, 0x46, 2, 0, 0, 0] else { return false }
        let length = bytes[8...11].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return Int(length) == fileSize
    }

    static func isValidFile(_ url: URL) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              let reader = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? reader.close() }
        guard let header = try? reader.read(upToCount: 12) else { return false }
        return isValidHeader(header, fileSize: size)
    }
}

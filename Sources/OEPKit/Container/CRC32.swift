import Foundation
import CryptoKit

/// CRC-32 (IEEE 802.3), as used by ZIP. Slicing-by-8 for speed on multi-gigabyte files.
public struct CRC32: Sendable {
    private static let tables: [[UInt32]] = {
        var t = Array(repeating: Array(repeating: UInt32(0), count: 256), count: 8)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            t[0][i] = c
        }
        for i in 0..<256 {
            for k in 1..<8 { t[k][i] = (t[k - 1][i] >> 8) ^ t[0][Int(t[k - 1][i] & 0xFF)] }
        }
        return t
    }()

    private var crc: UInt32 = 0xFFFFFFFF
    public init() {}

    public mutating func update(_ buffer: UnsafeRawBufferPointer) {
        let t0 = CRC32.tables[0], t1 = CRC32.tables[1], t2 = CRC32.tables[2], t3 = CRC32.tables[3]
        let t4 = CRC32.tables[4], t5 = CRC32.tables[5], t6 = CRC32.tables[6], t7 = CRC32.tables[7]
        var c = crc
        let bytes = buffer.bindMemory(to: UInt8.self)
        var i = 0
        let n = bytes.count
        while i + 8 <= n {
            let a = c ^ (UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24)
            c = t7[Int(a & 0xFF)] ^ t6[Int((a >> 8) & 0xFF)] ^ t5[Int((a >> 16) & 0xFF)] ^ t4[Int(a >> 24)]
                ^ t3[Int(bytes[i + 4])] ^ t2[Int(bytes[i + 5])] ^ t1[Int(bytes[i + 6])] ^ t0[Int(bytes[i + 7])]
            i += 8
        }
        while i < n {
            c = t0[Int((c ^ UInt32(bytes[i])) & 0xFF)] ^ (c >> 8)
            i += 1
        }
        crc = c
    }

    public mutating func update(_ data: Data) { data.withUnsafeBytes { update($0) } }
    public var value: UInt32 { crc ^ 0xFFFFFFFF }

    public static func checksum(_ data: Data) -> UInt32 { var c = CRC32(); c.update(data); return c.value }
}

/// Size, CRC-32 and SHA-256 of a file, computed in one pass.
public struct FileDigest: Sendable, Hashable {
    public var size: UInt64
    public var crc32: UInt32
    public var sha256: String

    public static func of(_ data: Data) -> FileDigest {
        FileDigest(size: UInt64(data.count), crc32: CRC32.checksum(data), sha256: SHA256.hash(data: data).hexString)
    }

    public static func of(fileAt url: URL, progress: ((UInt64) -> Void)? = nil) throws -> FileDigest {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var crc = CRC32()
        var sha = SHA256()
        var total: UInt64 = 0
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) } ?? Data()
            if chunk.isEmpty { break }
            crc.update(chunk)
            sha.update(data: chunk)
            total += UInt64(chunk.count)
            progress?(total)
        }
        return FileDigest(size: total, crc32: crc.value, sha256: sha.finalize().hexString)
    }
}

extension Digest {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

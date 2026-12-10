import Foundation

/// Reads entries of a stored (uncompressed) ZIP, with ZIP64 support. Assets are never unpacked
/// as a whole: callers read byte ranges or copy a single entry out (spec 10.2).
public final class ZipReader {
    public struct Entry: Sendable, Hashable {
        public let name: String
        public let method: UInt16
        public let crc32: UInt32
        public let compressedSize: UInt64
        public let size: UInt64
        public let localHeaderOffset: UInt64
        public let hasExtraInLocalHeader: Bool
        public let flags: UInt16
        /// Byte offset of the entry's data in the archive.
        public internal(set) var dataOffset: UInt64
    }

    public enum ReaderError: Error, LocalizedError {
        case notAZip, truncated, compressed(String), encrypted(String), missing(String), crcMismatch(String)
        public var errorDescription: String? {
            switch self {
            case .notAZip: "This file is not a ZIP archive."
            case .truncated: "The archive is damaged or incomplete."
            case .compressed(let n): "“\(n)” is compressed; OEP entries must be stored."
            case .encrypted(let n): "“\(n)” is encrypted, which OEP does not allow."
            case .missing(let n): "“\(n)” is not in the package."
            case .crcMismatch(let n): "“\(n)” is damaged (checksum does not match)."
            }
        }
    }

    public let url: URL
    public private(set) var entries: [Entry] = []
    public private(set) var fileSize: UInt64 = 0
    private let handle: FileHandle
    private var index: [String: Int] = [:]

    public init(url: URL) throws {
        self.url = url
        handle = try FileHandle(forReadingFrom: url)
        fileSize = try handle.seekToEnd()
        try readCentralDirectory()
    }

    deinit { try? handle.close() }

    public func entry(_ name: String) -> Entry? { index[name].map { entries[$0] } }

    public func data(_ name: String) throws -> Data {
        guard let e = entry(name) else { throw ReaderError.missing(name) }
        guard e.method == 0 else { throw ReaderError.compressed(name) }
        return try read(at: e.dataOffset, count: Int(e.size))
    }

    /// Copies one entry to a file, checking its CRC.
    public func extract(_ name: String, to destination: URL) throws {
        guard let e = entry(name) else { throw ReaderError.missing(name) }
        guard e.method == 0 else { throw ReaderError.compressed(name) }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let out = try FileHandle(forWritingTo: destination)
        defer { try? out.close() }
        try handle.seek(toOffset: e.dataOffset)
        var remaining = e.size
        var crc = CRC32()
        while remaining > 0 {
            let n = Int(min(remaining, 8 << 20))
            let chunk = try autoreleasepool { try handle.read(upToCount: n) } ?? Data()
            if chunk.isEmpty { throw ReaderError.truncated }
            crc.update(chunk)
            try out.write(contentsOf: chunk)
            remaining -= UInt64(chunk.count)
        }
        if crc.value != e.crc32 { throw ReaderError.crcMismatch(name) }
    }

    /// The first bytes of the file, to check the `mimetype` signature.
    public func prefix(_ count: Int) throws -> Data { try read(at: 0, count: Int(min(UInt64(count), fileSize))) }

    // MARK: - Private

    private func read(at offset: UInt64, count: Int) throws -> Data {
        try handle.seek(toOffset: offset)
        let d = try handle.read(upToCount: count) ?? Data()
        if d.count != count { throw ReaderError.truncated }
        return d
    }

    private func readCentralDirectory() throws {
        guard fileSize >= 22 else { throw ReaderError.notAZip }
        let tailLength = Int(min(fileSize, 65_557))
        let tail = try read(at: fileSize - UInt64(tailLength), count: tailLength)
        var eocd: Int? = nil
        var i = tail.count - 22
        while i >= 0 {
            if tail.u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard let e = eocd else { throw ReaderError.notAZip }
        var count = UInt64(tail.u16(e + 10))
        var cdSize = UInt64(tail.u32(e + 12))
        var cdOffset = UInt64(tail.u32(e + 16))

        // ZIP64 locator sits right before the end record.
        if e >= 20, tail.u32(e - 20) == 0x07064b50 {
            let recordOffset = tail.u64(e - 20 + 8)
            let rec = try read(at: recordOffset, count: 56)
            guard rec.u32(0) == 0x06064b50 else { throw ReaderError.truncated }
            count = rec.u64(32); cdSize = rec.u64(40); cdOffset = rec.u64(48)
        }
        guard cdOffset + cdSize <= fileSize else { throw ReaderError.truncated }
        let cd = try read(at: cdOffset, count: Int(cdSize))
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= cd.count, cd.u32(p) == 0x02014b50 else { throw ReaderError.truncated }
            let flags = cd.u16(p + 8)
            let method = cd.u16(p + 10)
            let crc = cd.u32(p + 16)
            var comp = UInt64(cd.u32(p + 20))
            var size = UInt64(cd.u32(p + 24))
            let nameLen = Int(cd.u16(p + 28)), extraLen = Int(cd.u16(p + 30)), commentLen = Int(cd.u16(p + 32))
            var lho = UInt64(cd.u32(p + 42))
            guard p + 46 + nameLen + extraLen <= cd.count else { throw ReaderError.truncated }
            let nameData = cd.subdata(in: cd.startIndex + p + 46 ..< cd.startIndex + p + 46 + nameLen)
            let name = String(decoding: nameData, as: UTF8.self)
            // ZIP64 extended information
            var x = p + 46 + nameLen
            let xEnd = x + extraLen
            while x + 4 <= xEnd {
                let id = cd.u16(x), len = Int(cd.u16(x + 2))
                if id == 0x0001 {
                    var f = x + 4
                    if size == 0xFFFFFFFF { size = cd.u64(f); f += 8 }
                    if comp == 0xFFFFFFFF { comp = cd.u64(f); f += 8 }
                    if lho == 0xFFFFFFFF { lho = cd.u64(f); f += 8 }
                }
                x += 4 + len
            }
            if flags & 0x1 != 0 { throw ReaderError.encrypted(name) }
            entries.append(Entry(name: name, method: method, crc32: crc, compressedSize: comp, size: size,
                                 localHeaderOffset: lho, hasExtraInLocalHeader: false, flags: flags, dataOffset: 0))
            p += 46 + nameLen + extraLen + commentLen
        }
        // Data offsets come from each local header (its extra field may differ from the central one).
        for k in entries.indices {
            let h = try read(at: entries[k].localHeaderOffset, count: 30)
            guard h.u32(0) == 0x04034b50 else { throw ReaderError.truncated }
            let n = UInt64(h.u16(26)), x = UInt64(h.u16(28))
            entries[k].dataOffset = entries[k].localHeaderOffset + 30 + n + x
            index[entries[k].name] = k
        }
    }
}

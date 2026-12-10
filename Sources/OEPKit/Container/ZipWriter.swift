import Foundation

/// Writes an OEP container: a ZIP archive whose entries are all stored uncompressed (spec 3.1).
///
/// - `mimetype` must be added first; it gets no extra field.
/// - Entries are aligned to `alignment` bytes with a padding extra field, so players can read
///   assets straight from disk or over HTTP range requests.
/// - ZIP64 records are written whenever a size or offset needs them.
/// - No data descriptors: each file's CRC is computed before its header is written.
public final class ZipWriter {
    public enum WriterError: Error, LocalizedError {
        case mimetypeNotFirst, badName(String), duplicate(String)
        public var errorDescription: String? {
            switch self {
            case .mimetypeNotFirst: "The mimetype entry must be the first entry in the package."
            case .badName(let n): "“\(n)” is not a valid entry name."
            case .duplicate(let n): "“\(n)” is in the package twice."
            }
        }
    }

    private struct Entry {
        var name: [UInt8]
        var crc: UInt32
        var size: UInt64
        var localHeaderOffset: UInt64
    }

    private let handle: FileHandle
    private var offset: UInt64 = 0
    private var entries: [Entry] = []
    private var names = Set<String>()
    public let alignment: Int
    private let dosTime: UInt16
    private let dosDate: UInt16

    public init(url: URL, alignment: Int = 4096, date: Date = Date()) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
        self.alignment = max(1, alignment)
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents(in: TimeZone.current, from: date)
        dosTime = UInt16(((c.hour ?? 0) << 11) | ((c.minute ?? 0) << 5) | ((c.second ?? 0) / 2))
        dosDate = UInt16((max(0, (c.year ?? 1980) - 1980) << 9) | ((c.month ?? 1) << 5) | (c.day ?? 1))
    }

    /// Adds in-memory data, such as `mimetype` or `manifest.json`.
    public func add(name: String, data: Data) throws {
        let digest = FileDigest.of(data)
        try writeHeader(name: name, digest: digest)
        try write(data)
    }

    /// Adds a file from disk. Pass a digest you already computed to avoid reading the file twice.
    public func add(name: String, fileAt url: URL, digest known: FileDigest? = nil, progress: ((UInt64) -> Void)? = nil) throws {
        let digest = try known ?? FileDigest.of(fileAt: url)
        try writeHeader(name: name, digest: digest)
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var copied: UInt64 = 0
        while true {
            let chunk = try autoreleasepool { try input.read(upToCount: 8 << 20) } ?? Data()
            if chunk.isEmpty { break }
            try write(chunk)
            copied += UInt64(chunk.count)
            progress?(copied)
        }
    }

    /// Writes the central directory and closes the file.
    public func finish() throws {
        let cdStart = offset
        for e in entries {
            let needs64 = e.size >= 0xFFFFFFFF || e.localHeaderOffset >= 0xFFFFFFFF
            var extra = Data()
            if needs64 {
                var fields = Data()
                if e.size >= 0xFFFFFFFF { fields.le64(e.size); fields.le64(e.size) }
                if e.localHeaderOffset >= 0xFFFFFFFF { fields.le64(e.localHeaderOffset) }
                extra.le16(0x0001); extra.le16(UInt16(fields.count)); extra.append(fields)
            }
            var h = Data()
            h.le32(0x02014b50)
            h.le16(0x031E)                      // made by: Unix, spec 3.0
            h.le16(needs64 ? 45 : 20)            // version needed
            h.le16(0x0800)                       // UTF-8 names
            h.le16(0)                            // stored
            h.le16(dosTime); h.le16(dosDate)
            h.le32(e.crc)
            h.le32(e.size >= 0xFFFFFFFF ? 0xFFFFFFFF : UInt32(e.size))
            h.le32(e.size >= 0xFFFFFFFF ? 0xFFFFFFFF : UInt32(e.size))
            h.le16(UInt16(e.name.count)); h.le16(UInt16(extra.count)); h.le16(0)
            h.le16(0); h.le16(0)                 // disk, internal attributes
            h.le32(0o100644 << 16)               // external attributes: regular file, rw-r--r--
            h.le32(e.localHeaderOffset >= 0xFFFFFFFF ? 0xFFFFFFFF : UInt32(e.localHeaderOffset))
            h.append(contentsOf: e.name); h.append(extra)
            try write(h)
        }
        let cdSize = offset - cdStart
        let count = UInt64(entries.count)
        let zip64 = count >= 0xFFFF || cdStart >= 0xFFFFFFFF || cdSize >= 0xFFFFFFFF
        if zip64 {
            let recordOffset = offset
            var r = Data()
            r.le32(0x06064b50); r.le64(44); r.le16(0x031E); r.le16(45)
            r.le32(0); r.le32(0); r.le64(count); r.le64(count); r.le64(cdSize); r.le64(cdStart)
            r.le32(0x07064b50); r.le32(0); r.le64(recordOffset); r.le32(1)
            try write(r)
        }
        var end = Data()
        end.le32(0x06054b50); end.le16(0); end.le16(0)
        end.le16(zip64 ? 0xFFFF : UInt16(count)); end.le16(zip64 ? 0xFFFF : UInt16(count))
        end.le32(zip64 ? 0xFFFFFFFF : UInt32(cdSize)); end.le32(zip64 ? 0xFFFFFFFF : UInt32(cdStart))
        end.le16(0)
        try write(end)
        try handle.synchronize()
        try handle.close()
    }

    // MARK: - Private

    private func writeHeader(name: String, digest: FileDigest) throws {
        guard ZipWriter.isValid(name) else { throw WriterError.badName(name) }
        guard !names.contains(name) else { throw WriterError.duplicate(name) }
        let isMimetype = name == "mimetype"
        if isMimetype && !entries.isEmpty { throw WriterError.mimetypeNotFirst }
        if !isMimetype && entries.isEmpty { throw WriterError.mimetypeNotFirst }
        names.insert(name)

        let nameBytes = Array(name.utf8)
        let headerOffset = offset
        let needs64 = digest.size >= 0xFFFFFFFF
        var extra = Data()
        if needs64 { extra.le16(0x0001); extra.le16(16); extra.le64(digest.size); extra.le64(digest.size) }
        if !isMimetype && alignment > 1 {
            // Pad with an extra field (id 0xD935, as zipalign does) so the data starts on a boundary.
            let base = headerOffset + 30 + UInt64(nameBytes.count) + UInt64(extra.count)
            var pad = (UInt64(alignment) - (base + 4) % UInt64(alignment)) % UInt64(alignment)
            if pad + 4 > 0xFFFF { pad = 0 }
            extra.le16(0xD935); extra.le16(UInt16(pad)); extra.append(Data(count: Int(pad)))
        }
        var h = Data()
        h.le32(0x04034b50)
        h.le16(needs64 ? 45 : 20)
        h.le16(0x0800)
        h.le16(0)
        h.le16(dosTime); h.le16(dosDate)
        h.le32(digest.crc32)
        h.le32(needs64 ? 0xFFFFFFFF : UInt32(digest.size))
        h.le32(needs64 ? 0xFFFFFFFF : UInt32(digest.size))
        h.le16(UInt16(nameBytes.count)); h.le16(UInt16(extra.count))
        h.append(contentsOf: nameBytes); h.append(extra)
        try write(h)
        entries.append(Entry(name: nameBytes, crc: digest.crc32, size: digest.size, localHeaderOffset: headerOffset))
    }

    private func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        offset += UInt64(data.count)
    }

    public static func isValid(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("/") && !name.contains("\\") && name.utf8.count < 0xFFFF
            && !name.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0.isEmpty }
    }
}

extension Data {
    mutating func le16(_ v: UInt16) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }
    mutating func le32(_ v: UInt32) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }
    mutating func le64(_ v: UInt64) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }

    func u16(_ at: Int) -> UInt16 { UInt16(self[startIndex + at]) | UInt16(self[startIndex + at + 1]) << 8 }
    func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) | UInt32(u16(at + 2)) << 16 }
    func u64(_ at: Int) -> UInt64 { UInt64(u32(at)) | UInt64(u32(at + 4)) << 32 }
}

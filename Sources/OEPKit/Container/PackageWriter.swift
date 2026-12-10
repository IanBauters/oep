import Foundation

/// Writes a complete `.oep` from a manifest, a navigation document and the asset files.
/// Sizes and SHA-256 checksums in the manifest are filled in from the files themselves.
public struct PackageWriter {
    public enum Source { case file(URL), data(Data) }

    public struct Progress: Sendable {
        public var phase: String
        public var fraction: Double
    }

    public var manifest: Manifest
    public var navigation: NavigationDocument?
    /// Asset id → where its bytes come from. Every asset in the manifest needs one.
    public var sources: [String: Source]
    public var alignment = 4096

    public init(manifest: Manifest, navigation: NavigationDocument?, sources: [String: Source]) {
        self.manifest = manifest; self.navigation = navigation; self.sources = sources
    }

    public enum WriteError: Error, LocalizedError {
        case missingSource(String)
        public var errorDescription: String? {
            if case .missingSource(let id) = self { return "No file was given for asset “\(id)”." }
            return nil
        }
    }

    @discardableResult
    public func write(to url: URL, progress: ((Progress) -> Void)? = nil) throws -> Manifest {
        var m = manifest
        let encoder = OEPJSON.encoder()

        // navigation.json is an asset like any other.
        var allSources = sources
        if let nav = navigation {
            let navID = m.navigation ?? "navigation"
            m.navigation = navID
            allSources[navID] = .data(try encoder.encode(nav))
            if m.assets[navID] == nil {
                m.assets[navID] = Asset(path: "navigation.json", type: "application/json", size: 0, sha256: "")
            }
        }

        // 1. Checksums.
        let ids = m.assets.keys.sorted { (m.assets[$0]!.path) < (m.assets[$1]!.path) }
        var digests: [String: FileDigest] = [:]
        let totalBytes = ids.reduce(UInt64(0)) { sum, id in
            switch allSources[id] {
            case .file(let u): return sum + ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.uint64Value ?? 0)
            case .data(let d): return sum + UInt64(d.count)
            case nil: return sum
            }
        }
        var done: UInt64 = 0
        for id in ids {
            guard let src = allSources[id] else { throw WriteError.missingSource(id) }
            let d: FileDigest
            switch src {
            case .data(let data): d = FileDigest.of(data)
            case .file(let u):
                let base = done
                d = try FileDigest.of(fileAt: u) { n in progress?(Progress(phase: "Checking files", fraction: Double(base + n) / Double(max(1, totalBytes)))) }
            }
            done += d.size
            digests[id] = d
            m.assets[id]?.size = d.size
            m.assets[id]?.sha256 = d.sha256
        }

        // 2. The archive.
        let writer = try ZipWriter(url: url, alignment: alignment)
        try writer.add(name: "mimetype", data: Data(OEP.mediaType.utf8))
        try writer.add(name: "manifest.json", data: try encoder.encode(m))
        done = 0
        for id in ids {
            let a = m.assets[id]!
            switch allSources[id]! {
            case .data(let data): try writer.add(name: a.path, data: data)
            case .file(let u):
                let base = done
                try writer.add(name: a.path, fileAt: u, digest: digests[id]) { n in
                    progress?(Progress(phase: "Writing package", fraction: Double(base + n) / Double(max(1, totalBytes))))
                }
            }
            done += a.size
        }
        try writer.finish()
        progress?(Progress(phase: "Done", fraction: 1))
        return m
    }
}

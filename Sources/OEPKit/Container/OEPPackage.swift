import Foundation

/// An opened `.oep` file (or an exploded package folder).
public final class OEPPackage {
    public enum PackageError: Error, LocalizedError {
        case badMimetype, noManifest, badJSON(String, Error)
        public var errorDescription: String? {
            switch self {
            case .badMimetype: "This is not an Open Edition Package: the mimetype entry is missing or wrong."
            case .noManifest: "The package has no manifest.json."
            case .badJSON(let name, let e): "\(name) could not be read: \(e.localizedDescription)"
            }
        }
    }

    public let url: URL
    public let manifest: Manifest
    public let navigation: NavigationDocument?
    public let zip: ZipReader?
    private let folder: URL?
    private lazy var cacheDir: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OEP-\(manifest.id)-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    public init(url: URL) throws {
        self.url = url
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let decoder = OEPJSON.decoder()
        let localZip: ZipReader?
        let localFolder: URL?
        let manifestData: Data
        if isDir.boolValue {
            localFolder = url; localZip = nil
            guard let m = try? Data(contentsOf: url.appendingPathComponent("manifest.json")) else { throw PackageError.noManifest }
            manifestData = m
        } else {
            localFolder = nil
            let z = try ZipReader(url: url)
            localZip = z
            guard z.entries.first?.name == "mimetype", (try? z.data("mimetype")) == Data(OEP.mediaType.utf8) else { throw PackageError.badMimetype }
            guard let m = try? z.data("manifest.json") else { throw PackageError.noManifest }
            manifestData = m
        }
        let m: Manifest
        do { m = try decoder.decode(Manifest.self, from: manifestData) } catch { throw PackageError.badJSON("manifest.json", error) }
        var navData: Data? = nil
        if let navID = m.navigation, let navAsset = m.assets[navID] {
            navData = try? rawData(path: navAsset.path, zip: localZip, folder: localFolder)
        } else {
            navData = try? rawData(path: "navigation.json", zip: localZip, folder: localFolder)
        }
        var nav: NavigationDocument? = nil
        if let d = navData {
            do { nav = try decoder.decode(NavigationDocument.self, from: d) } catch { throw PackageError.badJSON("navigation.json", error) }
        }
        zip = localZip
        folder = localFolder
        manifest = m
        navigation = nav
    }

    /// A file URL for an asset that players can hand to a media framework.
    /// Packages on disk are read in place for folders; zipped entries are copied out once and cached.
    public func fileURL(forAsset id: String) throws -> URL {
        guard let a = manifest.assets[id] else { throw ZipReader.ReaderError.missing(id) }
        if let folder { return folder.appendingPathComponent(a.path) }
        let ext = (a.path as NSString).pathExtension
        let dest = cacheDir.appendingPathComponent("\(id).\(ext.isEmpty ? "bin" : ext)")
        if !FileManager.default.fileExists(atPath: dest.path) { try zip?.extract(a.path, to: dest) }
        return dest
    }

    public func data(forAsset id: String) throws -> Data {
        guard let a = manifest.assets[id] else { throw ZipReader.ReaderError.missing(id) }
        return try rawData(path: a.path, zip: zip, folder: folder)
    }

    /// Every entry name in the archive (or file in the folder), relative to the package root.
    public var entryNames: [String] {
        if let zip { return zip.entries.map(\.name) }
        guard let folder, let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var out: [String] = []
        let base = folder.standardizedFileURL.path + "/"
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            out.append(String(u.standardizedFileURL.path.dropFirst(base.count)))
        }
        return out
    }

    public func size(ofEntry name: String) -> UInt64? {
        if let zip { return zip.entry(name)?.size }
        guard let folder else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? NSNumber)?.uint64Value
    }

    public func removeCache() { try? FileManager.default.removeItem(at: cacheDir) }
}

private func rawData(path: String, zip: ZipReader?, folder: URL?) throws -> Data {
    if let zip { return try zip.data(path) }
    guard let folder else { throw ZipReader.ReaderError.missing(path) }
    return try Data(contentsOf: folder.appendingPathComponent(path))
}

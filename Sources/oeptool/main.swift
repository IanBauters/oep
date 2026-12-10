import Foundation
import OEPKit

// oeptool: inspect and validate Open Edition Packages from the command line.
//
//   oeptool validate Film.oep [--checksums]
//   oeptool info Film.oep
//   oeptool list Film.oep

let args = Array(CommandLine.arguments.dropFirst())

func usage() -> Never {
    print("""
    oeptool \(OEP.version) — Open Edition Package tool

      oeptool validate <file.oep> [--checksums]   check a package against the spec
      oeptool info <file.oep>                      show the edition, titles and screens
      oeptool list <file.oep>                      list the entries in the archive
    """)
    exit(2)
}

guard args.count >= 2 else { usage() }
let url = URL(fileURLWithPath: args[1])

switch args[0] {
case "validate":
    let issues = Validator.validatePackage(at: url, verifyChecksums: args.contains("--checksums"))
    let errors = issues.filter { $0.severity == .error }.count
    let warnings = issues.filter { $0.severity == .warning }.count
    for i in issues.sorted(by: { $0.severity > $1.severity }) {
        let tag = i.severity == .error ? "error  " : i.severity == .warning ? "warning" : "info   "
        print("\(tag)  [\(i.rule)] \(i.message)")
    }
    print(errors == 0 ? "✓ Conforms to OEP \(OEP.version) (\(warnings) warning\(warnings == 1 ? "" : "s"))" : "✗ \(errors) error\(errors == 1 ? "" : "s"), \(warnings) warning\(warnings == 1 ? "" : "s")")
    exit(errors == 0 ? 0 : 1)

case "info":
    do {
        let p = try OEPPackage(url: url)
        let m = p.manifest
        print("\(m.edition.title.resolve(m.languages)) · \(m.edition.kind.rawValue) · \(m.profile.rawValue) · OEP \(m.oep)")
        print("Languages: \(m.languages.joined(separator: ", "))")
        print("\nTitles")
        for t in m.titles { print("  \(t.id)  [\(t.role.rawValue)\(t.extraType.map { "/" + $0.rawValue } ?? "")]  \(t.title.resolve(m.languages))  \(t.chapters?.count ?? 0) chapters") }
        if let nav = p.navigation {
            print("\nScreens (home: \(nav.home))")
            for s in nav.screens { print("  \(s.id)  \(s.name.resolve(m.languages))  \(s.buttons.count) buttons") }
        }
        let total = m.assets.values.reduce(UInt64(0)) { $0 + $1.size }
        print("\n\(m.assets.count) assets, \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))")
    } catch { print("✗ \(error.localizedDescription)"); exit(1) }

case "list":
    do {
        let z = try ZipReader(url: url)
        for e in z.entries { print(String(format: "%12llu  @%-12llu %@", e.size, e.dataOffset, e.name)) }
    } catch { print("✗ \(error.localizedDescription)"); exit(1) }

default:
    usage()
}

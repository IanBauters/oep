import XCTest
@testable import OEPKit

final class PackageTests: XCTestCase {

    func testCRC32KnownValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926)
        XCTAssertEqual(CRC32.checksum(Data()), 0)
        // Slicing-by-8 path and tail path agree with a byte-at-a-time reference.
        let bytes = Data((0..<10_007).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        var ref: UInt32 = 0xFFFFFFFF
        for b in bytes {
            ref ^= UInt32(b)
            for _ in 0..<8 { ref = (ref & 1) != 0 ? (0xEDB88320 ^ (ref >> 1)) : (ref >> 1) }
        }
        XCTAssertEqual(CRC32.checksum(bytes), ref ^ 0xFFFFFFFF)
    }

    func sample() -> (Manifest, NavigationDocument, [String: PackageWriter.Source]) {
        let feature = Title(id: "feature", role: .feature, title: LocalizedText("Sweet"), video: "vid-feature",
                            chapters: [Chapter(start: 0, title: LocalizedText("Opening")), Chapter(start: 61.5, title: LocalizedText("Kitchen"))])
        let assets = ["vid-feature": Asset(path: "media/feature.mp4", type: "video/mp4", size: 0, sha256: "")]
        let m = Manifest(profile: .baseline, id: UUID().uuidString, edition: Edition(kind: .film, title: LocalizedText("Sweet")),
                         languages: ["en"], titles: [feature], assets: assets)
        let style = NavButtonStyle(font: FontSpec(family: "Inter", weight: 600, size: 44), align: "leading",
                                normal: .init(color: "#FFFFFFCC"), focused: .init(color: "#FFFFFF", background: "#FFFFFF29", outline: "#F2C14E"),
                                activated: .init(color: "#000000", background: "#FFFFFF"))
        let play = NavButton(id: "play", label: LocalizedText("Play film"), spokenLabel: LocalizedText("Play the film"),
                          rect: Rect(x: 240, y: 500, w: 520, h: 72), focus: Focus(down: "ch2"), action: .play(title: "feature", chapter: nil, version: nil, then: nil))
        let ch2 = NavButton(id: "ch2", label: LocalizedText("Kitchen"), spokenLabel: LocalizedText("Play from the kitchen scene"),
                         rect: Rect(x: 240, y: 590, w: 520, h: 72), focus: Focus(up: "play"), action: .play(title: "feature", chapter: 1, version: nil, then: nil))
        let screen = Screen(id: "main", name: LocalizedText("Main"), background: Background(type: .color, color: "#1C1218"),
                            buttonStyle: style, buttons: [play, ch2], defaultFocus: "play")
        let nav = NavigationDocument(home: "main", screens: [screen])
        let video = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
        return (m, nav, ["vid-feature": .data(video)])
    }

    func testRoundTripAndValidate() throws {
        let (m, nav, sources) = sample()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).oep")
        defer { try? FileManager.default.removeItem(at: url) }
        let written = try PackageWriter(manifest: m, navigation: nav, sources: sources).write(to: url)
        XCTAssertEqual(written.assets["vid-feature"]?.size, 200_000)

        // mimetype first, uncompressed, readable from the first bytes.
        let head = try Data(contentsOf: url).prefix(64)
        XCTAssertEqual(String(decoding: head[30..<38], as: UTF8.self), "mimetype")
        XCTAssertEqual(String(decoding: head[38..<(38 + OEP.mediaType.utf8.count)], as: UTF8.self), OEP.mediaType)

        let pkg = try OEPPackage(url: url)
        XCTAssertEqual(pkg.manifest.titles.first?.chapters?[1].startSeconds ?? 0, 61.5, accuracy: 0.001)
        XCTAssertEqual(pkg.navigation?.screens.first?.buttons.count, 2)
        // Data is 4 KB aligned.
        let entry = try XCTUnwrap(pkg.zip?.entry("media/feature.mp4"))
        XCTAssertEqual(entry.dataOffset % 4096, 0)
        XCTAssertEqual(try pkg.data(forAsset: "vid-feature").count, 200_000)

        let issues = Validator.validatePackage(at: url, verifyChecksums: true)
        XCTAssertEqual(issues.filter { $0.severity == .error }.map(\.message), [])
    }

    func testValidatorFindsUnreachableButton() {
        var (m, nav, _) = sample()
        m.assets["vid-feature"]?.sha256 = String(repeating: "0", count: 64)
        nav.screens[0].buttons[1].focus = Focus()
        nav.screens[0].buttons[0].focus = Focus()
        let issues = Validator.validate(manifest: m, navigation: nav)
        XCTAssertTrue(issues.contains { $0.rule == "reachable" })
    }

    func testPlayerFollowsFocusAndActions() {
        let (m, nav, _) = sample()
        var p = MenuPlayer(manifest: m, navigation: nav)
        XCTAssertEqual(p.focusID, "play")
        p.move(.down)
        XCTAssertEqual(p.focusID, "ch2")
        p.activate()
        XCTAssertEqual(p.request, .playTitle(id: "feature", start: 61.5, chapterIndex: 1))
        p.finishPlayback(at: 300)
        XCTAssertNil(p.request)
        XCTAssertEqual(p.memory.lastPosition["feature"], 300)
    }

    func testActionJSONRoundTrip() throws {
        let a = Action.setSubtitles(title: "feature", track: nil, then: .goto(screen: "main", then: nil))
        let data = try OEPJSON.encoder().encode(a)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"off\""))
        XCTAssertEqual(try OEPJSON.decoder().decode(Action.self, from: data), a)
        let unknown = try OEPJSON.decoder().decode(Action.self, from: Data(#"{"type":"teleport"}"#.utf8))
        XCTAssertEqual(unknown, .unknown(type: "teleport"))
    }
}

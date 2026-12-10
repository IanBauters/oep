import Foundation
import AVFoundation
import AppKit
import ImageIO
import UniformTypeIdentifiers
import OEPKit

enum MediaTools {

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF), UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// Reads duration, size and codecs so the app can tell whether a file fits a profile.
    static func probe(_ url: URL, into item: inout MediaItem) async {
        item.byteSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
        switch item.kind {
        case .video, .audio:
            let asset = AVURLAsset(url: url)
            if let d = try? await asset.load(.duration), d.isNumeric { item.duration = d.seconds }
            if let v = try? await asset.loadTracks(withMediaType: .video).first {
                if let size = try? await v.load(.naturalSize), let tf = try? await v.load(.preferredTransform) {
                    let r = CGRect(origin: .zero, size: size).applying(tf)
                    item.width = Int(abs(r.width)); item.height = Int(abs(r.height))
                }
                if let fd = try? await v.load(.formatDescriptions).first {
                    item.videoCodec = fourCC(CMFormatDescriptionGetMediaSubType(fd))
                }
            }
            if let a = try? await asset.loadTracks(withMediaType: .audio).first,
               let fd = try? await a.load(.formatDescriptions).first {
                item.audioCodec = fourCC(CMFormatDescriptionGetMediaSubType(fd))
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee { item.audioChannels = Int(asbd.mChannelsPerFrame) }
            }
        case .image:
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                item.width = props[kCGImagePropertyPixelWidth] as? Int
                item.height = props[kCGImagePropertyPixelHeight] as? Int
            }
        default: break
        }
    }

    static func thumbnail(for url: URL, kind: MediaKind, at seconds: Double = 1, maxWidth: CGFloat = 480) async -> CGImage? {
        switch kind {
        case .video:
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: maxWidth, height: maxWidth)
            return try? await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        case .image:
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxWidth,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        case .document:
            guard let doc = CGPDFDocument(url as CFURL), let page = doc.page(at: 1) else { return nil }
            let box = page.getBoxRect(.mediaBox)
            let scale = maxWidth / max(1, box.width)
            let w = Int(box.width * scale), h = Int(box.height * scale)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
            ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            ctx.drawPDFPage(page)
            return ctx.makeImage()
        default:
            return nil
        }
    }

    static func fullImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Whether a file can go into a package of this profile as it is.
    static func fits(_ item: MediaItem, profile: Profile) -> Bool {
        let ext = (item.fileName as NSString).pathExtension.lowercased()
        switch item.kind {
        case .video:
            guard ["mp4", "m4v"].contains(ext) else { return false }
            let v = item.videoCodec ?? "", a = item.audioCodec
            let videoOK = profile == .baseline ? v == "avc1" && (item.height ?? 0) <= 1080 : ["avc1", "hvc1", "hev1", "av01"].contains(v)
            let audioOK = a == nil || (profile == .baseline ? a == "aac" : ["aac", "ec-3", "fLaC", "opus"].contains(a!))
            return videoOK && audioOK
        case .audio:
            return ["m4a", "mp4"].contains(ext) && (item.audioCodec == "aac" || (profile == .enhanced && ["ec-3", "fLaC", "opus"].contains(item.audioCodec ?? "")))
        case .image: return ["png", "jpg", "jpeg"].contains(ext) || (profile == .enhanced && ["avif", "heic", "heif"].contains(ext))
        case .subtitle: return ext == "vtt" || (profile == .enhanced && ext == "ttml")
        case .document: return ext == "pdf"
        case .font: return ["ttf", "otf"].contains(ext)
        }
    }

    /// Converts a video or audio file to H.264/AAC MP4 (or AAC M4A), the Baseline formats.
    static func convertToBaseline(_ url: URL, kind: MediaKind, to out: URL, progress: @escaping (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: out)
        let asset = AVURLAsset(url: url)
        let preset = kind == .audio ? AVAssetExportPresetAppleM4A : AVAssetExportPreset1920x1080
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw NSError(domain: "OEPStudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) can't be converted on this Mac."])
        }
        session.outputURL = out
        session.outputFileType = kind == .audio ? .m4a : .mp4
        session.shouldOptimizeForNetworkUse = true
        let timer = Task {
            while !Task.isCancelled { progress(Double(session.progress)); try? await Task.sleep(nanoseconds: 200_000_000) }
        }
        await session.export()
        timer.cancel()
        if session.status != .completed {
            throw session.error ?? NSError(domain: "OEPStudio", code: 2, userInfo: [NSLocalizedDescriptionKey: "Converting \(url.lastPathComponent) failed."])
        }
        progress(1)
    }

    /// SubRip to WebVTT.
    static func srtToVTT(_ srt: String) -> String {
        var out = "WEBVTT\n\n"
        for line in srt.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.contains("-->") { out += line.replacingOccurrences(of: ",", with: ".") + "\n" } else { out += line + "\n" }
        }
        return out
    }

    static func pngData(from url: URL) -> Data? {
        guard let img = fullImage(url) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": "video/mp4"; case "m4a": "audio/mp4"; case "png": "image/png"; case "jpg", "jpeg": "image/jpeg"
        case "avif": "image/avif"; case "heic", "heif": "image/heif"; case "vtt": "text/vtt"; case "ttml": "application/ttml+xml"
        case "pdf": "application/pdf"; case "ttf": "font/ttf"; case "otf": "font/otf"; case "json": "application/json"
        default: "application/octet-stream"
        }
    }
}

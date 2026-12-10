import Foundation
import AVFoundation
import CoreVideo
import CoreGraphics

/// Renders a menu's motion background (intro + one loop) to an H.264 MP4, frame by frame,
/// with the same drawing code the editor shows.
enum LoopRenderer {
    enum RenderError: Error, LocalizedError {
        case writerFailed(String)
        var errorDescription: String? { if case .writerFailed(let s) = self { return "Rendering the menu failed: \(s)" }; return nil }
    }

    static let fps: Int32 = 30

    static func render(screen: MenuScreen, backgroundImage: CGImage?, to url: URL,
                       width: Int = 1920, height: Int = 1080, progress: @escaping (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 10_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: Int(fps)
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { throw RenderError.writerFailed("cannot add video input") }
        writer.add(input)
        guard writer.startWriting() else { throw RenderError.writerFailed(writer.error?.localizedDescription ?? "could not start") }
        writer.startSession(atSourceTime: .zero)

        let total = Int((screen.totalLength * Double(fps)).rounded())
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for frame in 0..<total {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            guard let pool = adaptor.pixelBufferPool else { throw RenderError.writerFailed("no pixel buffer pool") }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buffer = pb else { throw RenderError.writerFailed("no pixel buffer") }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
                TemplateRenderer.draw(ctx, size: CGSize(width: width, height: height), screen: screen,
                                      time: Double(frame) / Double(fps), backgroundImage: backgroundImage)
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)) {
                throw RenderError.writerFailed(writer.error?.localizedDescription ?? "frame \(frame)")
            }
            if frame % 15 == 0 { progress(Double(frame) / Double(max(1, total))) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw RenderError.writerFailed(writer.error?.localizedDescription ?? "unknown") }
        progress(1)
    }
}

import AppKit
import AVFoundation
import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let projectRoot: URL = {
    let candidate = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("scripts").path) {
        return candidate
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()
let coversDir = projectRoot.appendingPathComponent("Seed/media/covers", isDirectory: true)
let shortsDir = projectRoot.appendingPathComponent("Seed/media/shorts", isDirectory: true)
try FileManager.default.createDirectory(at: coversDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: shortsDir, withIntermediateDirectories: true)

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    var hue = h.truncatingRemainder(dividingBy: 1)
    if hue < 0 { hue += 1 }
    return NSColor(colorSpace: .sRGB, hue: hue, saturation: s, brightness: b, alpha: a).cgColor
}

func drawLinearGradient(_ ctx: CGContext, _ c1: CGColor, _ c2: CGColor, from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: sRGB, colors: [c1, c2] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: from, end: to,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func font(_ size: CGFloat, _ weight: NSFont.Weight) -> CTFont {
    NSFont.systemFont(ofSize: size, weight: weight) as CTFont
}

func attributed(_ text: String, font: CTFont, color: CGColor, kern: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: text, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        NSAttributedString.Key(kCTKernAttributeName as String): kern,
    ])
}

@discardableResult
func drawLine(_ ctx: CGContext, _ str: NSAttributedString, at origin: CGPoint) -> CGFloat {
    let line = CTLineCreateWithAttributedString(str)
    ctx.textPosition = origin
    CTLineDraw(line, ctx)
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

func lineWidth(_ str: NSAttributedString) -> CGFloat {
    CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(str), nil, nil, nil))
}

@discardableResult
func drawWrapped(_ ctx: CGContext, _ str: NSAttributedString, in rect: CGRect) -> CGFloat {
    let framesetter = CTFramesetterCreateWithAttributedString(str)
    let fit = CTFramesetterSuggestFrameSizeWithConstraints(
        framesetter, CFRange(location: 0, length: 0), nil,
        CGSize(width: rect.width, height: .greatestFiniteMagnitude), nil)
    let textRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: ceil(fit.height))
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0),
                                         CGPath(rect: textRect, transform: nil), nil)
    CTFrameDraw(frame, ctx)
    return textRect.height
}

func roundedRect(_ ctx: CGContext, _ rect: CGRect, radius: CGFloat, fill: CGColor) {
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setFillColor(fill)
    ctx.fillPath()
}

func circle(_ ctx: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor) {
    ctx.setFillColor(fill)
    ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                               width: radius * 2, height: radius * 2))
}

func fileSize(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int) ?? 0
}

struct Cover {
    let file: String
    let title: String
    let category: String
}

let covers: [Cover] = [
    Cover(file: "course-1.jpg", title: "SwiftUI с нуля", category: "ios"),
    Cover(file: "course-2.jpg", title: "Конкурентность в Swift", category: "ios"),
    Cover(file: "course-3.jpg", title: "Основы UI-дизайна", category: "design"),
    Cover(file: "course-4.jpg", title: "Figma для разработчиков", category: "design"),
    Cover(file: "course-5.jpg", title: "Vapor и серверный Swift", category: "backend"),
    Cover(file: "course-6.jpg", title: "PostgreSQL на практике", category: "backend"),
]

let palettes: [String: [(UInt32, UInt32)]] = [
    "ios":     [(0x2F6BFF, 0x4B2BC4), (0x1E88E5, 0x3F2A9E)],
    "design":  [(0xFF4F8B, 0xFF9A3D), (0xE8457A, 0xFFB347)],
    "backend": [(0x13A46B, 0x0E8C9A), (0x1F9D55, 0x127A8A)],
]

func renderCover(_ cover: Cover, variant: Int) throws -> URL {
    let width = 1280, height = 720
    let W = CGFloat(width), H = CGFloat(height)
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: 0, space: sRGB,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        throw NSError(domain: "cover", code: 1)
    }
    let pal = palettes[cover.category]!
    let (c1, c2) = pal[variant % pal.count]

    drawLinearGradient(ctx, rgb(c1), rgb(c2), from: CGPoint(x: 0, y: H), to: CGPoint(x: W, y: 0))

    circle(ctx, center: CGPoint(x: W - 170, y: H - 120), radius: 260, fill: rgb(0xFFFFFF, 0.10))
    circle(ctx, center: CGPoint(x: W - 40, y: 140), radius: 170, fill: rgb(0xFFFFFF, 0.08))
    circle(ctx, center: CGPoint(x: 120, y: -60), radius: 220, fill: rgb(0x000000, 0.08))

    drawLinearGradient(ctx, rgb(0x000000, 0.28), rgb(0x000000, 0.0),
                       from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: H * 0.6))

    let margin: CGFloat = 80

    let labelFont = font(26, .semibold)
    let label = attributed(cover.category.uppercased(), font: labelFont, color: rgb(0xFFFFFF), kern: 3)
    let labelW = lineWidth(label)
    let pill = CGRect(x: margin, y: H - margin - 52, width: labelW + 44, height: 52)
    roundedRect(ctx, pill, radius: 26, fill: rgb(0xFFFFFF, 0.22))
    let ascent = CTFontGetAscent(labelFont), descent = CTFontGetDescent(labelFont)
    drawLine(ctx, label, at: CGPoint(x: pill.minX + 22,
                                     y: pill.midY - (ascent - descent) / 2))

    let brand = attributed("Learnly", font: font(30, .bold), color: rgb(0xFFFFFF, 0.85))
    drawLine(ctx, brand, at: CGPoint(x: W - margin - lineWidth(brand), y: H - margin - 36))

    let titleFont = font(92, .heavy)
    let title = attributed(cover.title, font: titleFont, color: rgb(0xFFFFFF), kern: -1)
    drawWrapped(ctx, title, in: CGRect(x: margin, y: margin + 6, width: W - margin * 2 - 60, height: H))

    roundedRect(ctx, CGRect(x: margin, y: margin - 18, width: 120, height: 8), radius: 4,
                fill: rgb(0xFFFFFF, 0.9))

    guard let image = ctx.makeImage() else { throw NSError(domain: "cover", code: 2) }
    let url = coversDir.appendingPathComponent(cover.file)

    var quality: CGFloat = 0.86
    while true {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "cover", code: 3)
        }
        CGImageDestinationAddImage(dest, image, [
            kCGImageDestinationLossyCompressionQuality: quality,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw NSError(domain: "cover", code: 4) }
        if fileSize(url) <= 150_000 || quality <= 0.4 { break }
        quality -= 0.08
    }
    return url
}

print("== Обложки ==")
var variantByCategory: [String: Int] = [:]
for cover in covers {
    let v = variantByCategory[cover.category, default: 0]
    variantByCategory[cover.category] = v + 1
    let url = try renderCover(cover, variant: v)
    print("  \(url.lastPathComponent)  \(fileSize(url) / 1024) KB")
}

let videoWidth = 720, videoHeight = 1280
let fps: Int32 = 30
let durationSeconds = 6
let frameCount = Int(fps) * durationSeconds
let bitRate = 600_000

func drawShortFrame(_ ctx: CGContext, index n: Int, frame f: Int) {
    let W = CGFloat(videoWidth), H = CGFloat(videoHeight)
    let t = CGFloat(f) / CGFloat(frameCount)
    let seconds = CGFloat(f) / CGFloat(fps)
    let baseHue = CGFloat(n - 1) / 12

    let h1 = baseHue + t * 0.35
    let h2 = baseHue + 0.18 + t * 0.35
    let angle = seconds * 0.6
    let from = CGPoint(x: W / 2 + cos(angle) * W, y: H / 2 + sin(angle) * H / 2)
    let to = CGPoint(x: W / 2 - cos(angle) * W, y: H / 2 - sin(angle) * H / 2)
    drawLinearGradient(ctx, hsb(h1, 0.75, 0.92), hsb(h2, 0.85, 0.55), from: from, to: to)

    let cx = W / 2 + sin(seconds * 1.7) * (W * 0.32)
    let cy = H * 0.62 + sin(seconds * 2.3 + 1) * (H * 0.18)
    circle(ctx, center: CGPoint(x: cx, y: cy), radius: 120, fill: rgb(0xFFFFFF, 0.25))
    circle(ctx, center: CGPoint(x: cx, y: cy), radius: 70, fill: rgb(0xFFFFFF, 0.55))

    ctx.saveGState()
    ctx.translateBy(x: W / 2 - sin(seconds * 1.3) * (W * 0.28), y: H * 0.3)
    ctx.rotate(by: seconds * 1.5)
    roundedRect(ctx, CGRect(x: -60, y: -60, width: 120, height: 120), radius: 20,
                fill: hsb(h1 + 0.5, 0.6, 1.0, 0.85))
    ctx.restoreGState()

    let title = attributed("Short #\(n)", font: font(110, .heavy), color: rgb(0xFFFFFF))
    drawLine(ctx, title, at: CGPoint(x: (W - lineWidth(title)) / 2, y: H * 0.47))

    let subtitle = attributed("Learnly · демо-ролик", font: font(36, .medium), color: rgb(0xFFFFFF, 0.85))
    drawLine(ctx, subtitle, at: CGPoint(x: (W - lineWidth(subtitle)) / 2, y: H * 0.47 - 64))

    let counter = attributed(String(format: "кадр %03d / %d   %.1f s", f + 1, frameCount, Double(seconds)),
                             font: font(30, .semibold), color: rgb(0xFFFFFF, 0.9))
    drawLine(ctx, counter, at: CGPoint(x: 60, y: 120))
    let barRect = CGRect(x: 60, y: 70, width: W - 120, height: 16)
    roundedRect(ctx, barRect, radius: 8, fill: rgb(0xFFFFFF, 0.25))
    let filled = CGRect(x: barRect.minX, y: barRect.minY,
                        width: max(16, barRect.width * CGFloat(f + 1) / CGFloat(frameCount)),
                        height: barRect.height)
    roundedRect(ctx, filled, radius: 8, fill: rgb(0xFFFFFF))
}

func renderShort(_ n: Int) async throws -> URL {
    let url = shortsDir.appendingPathComponent(String(format: "short-%02d.mp4", n))
    try? FileManager.default.removeItem(at: url)

    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true

    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: videoWidth,
        AVVideoHeightKey: videoHeight,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoExpectedSourceFrameRateKey: Int(fps),
            AVVideoMaxKeyFrameIntervalKey: Int(fps) * 2,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAllowFrameReorderingKey: true,
        ] as [String: Any],
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
    ])
    input.expectsMediaDataInRealTime = false

    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: videoWidth,
        kCVPixelBufferHeightKey as String: videoHeight,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
    ])

    guard writer.canAdd(input) else { throw NSError(domain: "short", code: 1) }
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? NSError(domain: "short", code: 2) }
    writer.startSession(atSourceTime: .zero)

    for f in 0..<frameCount {
        while !input.isReadyForMoreMediaData {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        guard let pool = adaptor.pixelBufferPool else { throw NSError(domain: "short", code: 3) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        guard let buffer = pb else { throw NSError(domain: "short", code: 4) }

        CVPixelBufferLockBaseAddress(buffer, [])
        let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: videoWidth, height: videoHeight, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: sRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        drawShortFrame(ctx, index: n, frame: f)
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let time = CMTime(value: CMTimeValue(f), timescale: fps)
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? NSError(domain: "short", code: 5)
        }
    }

    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: fps))
    await writer.finishWriting()
    if writer.status != .completed {
        throw writer.error ?? NSError(domain: "short", code: 6)
    }
    return url
}

print("== Шорты ==")
for n in 1...12 {
    let url = try await renderShort(n)
    print("  \(url.lastPathComponent)  \(fileSize(url) / 1024) KB")
}

print("Готово: \(coversDir.path)\n        \(shortsDir.path)")

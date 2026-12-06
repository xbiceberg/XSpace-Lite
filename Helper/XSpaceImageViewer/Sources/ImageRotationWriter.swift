import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// 把「向左/向右翻转」真正写回原文件。
///
/// 做法：整幅（按 EXIF 摆正）解码 → 旋转 90° → 连同原元数据写进同目录临时文件 →
/// 用 `replaceItemAt` 原子替换。失败时原文件分毫不动，临时文件被清掉。
///
/// 不支持的情况会明确返回原因：只读文件、动图（会丢帧）、PDF/Sketch、
/// 以及 ImageIO 不支持写入的编码（例如 SVG）。
enum ImageRotationWriter {
    struct Outcome {
        let saved: Bool
        let message: String
    }

    /// degrees 只接受 ±90 / ±180 这类四分之一圈。
    static func rotateInPlace(url: URL, clockwise: Bool) -> Outcome {
        let ext = url.pathExtension.lowercased()

        guard ext != "pdf", ext != "sketch" else {
            return Outcome(saved: false, message: "PDF/Sketch 不支持写回")
        }
        guard FileManager.default.isWritableFile(atPath: url.path) else {
            return Outcome(saved: false, message: "文件只读，无法保存")
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let typeID = CGImageSourceGetType(source) else {
            return Outcome(saved: false, message: "无法读取该图片")
        }
        // 动图只转第一帧会把动画毁掉，直接拒绝。
        if CGImageSourceGetCount(source) > 1, ext == "gif" {
            return Outcome(saved: false, message: "动图暂不支持写回")
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let pixelWidth = (properties[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let pixelHeight = (properties[kCGImagePropertyPixelHeight] as? Int) ?? 0

        // 用 thumbnail 路径取「全尺寸且已按 EXIF 摆正」的位图：直接读 CGImage 拿不到方向校正。
        let fullSide = max(pixelWidth, pixelHeight, 1)
        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: fullSide
        ]
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions as CFDictionary) else {
            return Outcome(saved: false, message: "解码失败")
        }
        let rotation: QuarterTurn = clockwise ? .clockwise : .counterClockwise
        guard let rotated = ImageDecoder.rotatedPrintBitmap(upright, rotation: rotation) else {
            return Outcome(saved: false, message: "旋转失败")
        }

        let directory = url.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".xspace-rotate-\(UUID().uuidString).\(ext.isEmpty ? "png" : ext)")
        guard let destination = CGImageDestinationCreateWithURL(tempURL as CFURL, typeID, 1, nil) else {
            return Outcome(saved: false, message: "该格式暂不支持写回（\(ext.uppercased() )）")
        }

        var outputProperties = properties
        outputProperties[kCGImagePropertyOrientation] = 1
        outputProperties.removeValue(forKey: kCGImagePropertyPixelWidth)
        outputProperties.removeValue(forKey: kCGImagePropertyPixelHeight)
        outputProperties.removeValue(forKey: kCGImagePropertyThumbnailImages)
        if typeID == UTType.jpeg.identifier as CFString || typeID == UTType.heic.identifier as CFString {
            outputProperties[kCGImageDestinationLossyCompressionQuality] = 0.95
        }
        CGImageDestinationAddImage(destination, rotated, outputProperties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: tempURL)
            return Outcome(saved: false, message: "写入临时文件失败")
        }

        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return Outcome(saved: false, message: "替换原文件失败：\(error.localizedDescription)")
        }
        return Outcome(saved: true, message: clockwise ? "已向右翻转并保存" : "已向左翻转并保存")
    }
}

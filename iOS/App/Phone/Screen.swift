import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct Screen: @unchecked Sendable {
    /// Enough to read small Korean text at half the native size.
    private static let height = 1280
    private static let sampleWidth = 24
    private static let sampleHeight = 48
    /// The status bar and the Dynamic Island, which changes with every step.
    private static let rowsOnTop = 3

    let image: CGImage
    private let sample: [UInt8]

    var size: CGSize { CGSize(width: image.width, height: image.height) }

    init?(_ data: Data) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.height,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        self.image = image
        sample = Array(Self.sample(image).dropFirst(Self.sampleWidth * Self.rowsOnTop))
    }

    var jpeg: Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return Data() }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    /// Ignores changes as small as a blinking cursor.
    func looksLike(_ other: Screen) -> Bool {
        let changed = zip(sample, other.sample).count { abs(Int($0) - Int($1)) > 12 }
        return changed * 100 <= sample.count
    }

    private static func sample(_ image: CGImage) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: sampleWidth * sampleHeight)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress,
                width: sampleWidth,
                height: sampleHeight,
                bitsPerComponent: 8,
                bytesPerRow: sampleWidth,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
            context?.interpolationQuality = .medium
            context?.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        }
        return pixels
    }
}

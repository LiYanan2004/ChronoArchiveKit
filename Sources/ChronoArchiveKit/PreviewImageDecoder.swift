import Foundation
import ImageIO

enum PreviewImageDecoder {
    static func decode(
        _ source: CGImageSource, size: CGSize, target: CGSize,
        columns: Int, rows: Int, byteLimit: Int
    ) -> CGImage? {
        guard byteLimit > 0, columns > 0, rows > 0, columns <= byteLimit / 4 / rows else { return nil }
        let cell = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
        let scale = min(1, max(target.width / cell.width, target.height / cell.height))
        let memoryScale = sqrt(CGFloat(byteLimit) / (4 * size.width * size.height))
        let ratio = min(scale, memoryScale)
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        if ratio >= 1 {
            return CGImageSourceCreateImageAtIndex(source, 0, options)
        }
        func thumbnail(scale: CGFloat) -> CGImage? {
            let limit = max(1, Int((max(size.width, size.height) * scale).rounded(.down)))
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: limit,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        }

        if columns == 1 && rows == 1 { return thumbnail(scale: ratio) }

        // Keep the intermediate raster bounded even when the source atlas is much larger.
        // Use the largest affordable intermediate to preserve detail at tile boundaries.
        let original: CGImage?
        if memoryScale < 1 {
            original = thumbnail(scale: memoryScale)
        } else {
            original = CGImageSourceCreateImageAtIndex(source, 0, options)
        }
        guard let original, !Task.isCancelled, original.width >= columns, original.height >= rows else { return nil }
        let sourceWidth = CGFloat(original.width) / CGFloat(columns)
        let sourceHeight = CGFloat(original.height) / CGFloat(rows)
        let width = max(1, Int((cell.width * ratio).rounded(.down)))
        let height = max(1, Int((cell.height * ratio).rounded(.down)))
        guard width <= byteLimit / 4 / columns / rows / height else { return nil }
        // A whole-atlas thumbnail can contain interpolated samples across tile seams.
        // Keep the crop centered and exclude the filter margin along shared axes.
        let horizontalInset: CGFloat = memoryScale < 1 && columns > 1 && sourceWidth >= 3 ? 1 : 0
        let verticalInset: CGFloat = memoryScale < 1 && rows > 1 && sourceHeight >= 3 ? 1 : 0
        guard let context = CGContext(
            data: nil, width: width * columns, height: height * rows,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        for row in 0..<rows {
            guard !Task.isCancelled else { return nil }
            for column in 0..<columns {
                // Image I/O rounds thumbnail dimensions independently of the grid.
                let left = (CGFloat(column) * sourceWidth).rounded()
                let top = (CGFloat(row) * sourceHeight).rounded()
                let region = CGRect(
                    x: left, y: top,
                    width: (CGFloat(column + 1) * sourceWidth).rounded() - left,
                    height: (CGFloat(row + 1) * sourceHeight).rounded() - top
                )
                let interior = region.insetBy(dx: horizontalInset, dy: verticalInset)
                guard let tile = original.cropping(to: interior) else { return nil }
                context.draw(tile, in: CGRect(
                    x: column * width, y: (rows - row - 1) * height, width: width, height: height
                ))
            }
        }
        return context.makeImage()
    }
}

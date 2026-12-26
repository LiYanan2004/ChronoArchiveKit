import ChronoArchiveCore
import Foundation
import ImageIO

/// Reads image headers once per compilation, without expanding the atlas into pixels.
struct ImageAssetValidator {
    private var dimensions: [URL: CGSize] = [:]

    mutating func pixelSize(for url: URL) throws -> CGSize {
        guard url.isFileURL else { throw ChronoArchiveError.invalidImageFile(url) }
        let fileURL = url.resolvedAttachmentURL
        if let size = dimensions[fileURL] { return size }
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else {
            throw ChronoArchiveError.invalidImageFile(fileURL)
        }
        let size = try Self.pixelSize(of: source, at: fileURL)
        dimensions[fileURL] = size
        return size
    }

    static func pixelSize(of source: CGImageSource, at url: URL) throws -> CGSize {
        guard let type = CGImageSourceGetType(source) as String?,
              type == "public.png" || type == "public.jpeg",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
            throw ChronoArchiveError.invalidImageFile(url)
        }
        // The archive embeds the original file. Grid coordinates refer to its stored pixels.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int,
           orientation != Int(CGImagePropertyOrientation.up.rawValue) {
            throw ChronoArchiveError.unsupportedImageOrientation(url, orientation)
        }
        return CGSize(width: width, height: height)
    }
}

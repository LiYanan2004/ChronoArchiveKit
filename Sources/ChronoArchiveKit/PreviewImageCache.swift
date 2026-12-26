import ChronoArchiveCore
import Foundation
import ImageIO

/// Owned by one preview. Render calls outside SwiftUI use a short-lived instance.
final class PreviewImageCache {
    private struct FileVersion: Equatable {
        let size: UInt64
        let modified: Date
        let fileNumber: UInt64

        init?(_ url: URL) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = attributes[.size] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date,
                  let fileNumber = attributes[.systemFileNumber] as? NSNumber else { return nil }
            self.size = size.uint64Value
            self.modified = modified
            self.fileNumber = fileNumber.uint64Value
        }
    }

    private struct Entry {
        let url: URL
        let version: FileVersion
        let columns: Int
        let rows: Int
        let requestedSize: CGSize
        let image: CGImage
        var cost: Int { image.bytesPerRow * image.height }
    }

    private let byteLimit: Int
    private var entries: [Entry] = []
    private var bytes = 0

    init(byteLimit: Int = 64 * 1024 * 1024) {
        self.byteLimit = max(0, byteLimit)
    }

    func image(at url: URL, pixelSize: CGSize, columns: Int = 1, rows: Int = 1) -> CGImage? {
        guard url.isFileURL, columns > 0, rows > 0,
              pixelSize.width.isFinite, pixelSize.height.isFinite,
              pixelSize.width > 0, pixelSize.height > 0 else { return nil }
        let resolvedURL = url.resolvedAttachmentURL
        let version = FileVersion(resolvedURL)
        if let index = entries.firstIndex(where: {
            $0.url == resolvedURL && $0.columns == columns && $0.rows == rows
        }) {
            let entry = entries.remove(at: index)
            if entry.version == version, entry.requestedSize.width >= pixelSize.width,
               entry.requestedSize.height >= pixelSize.height {
                entries.append(entry)
                return entry.image
            }
            bytes -= entry.cost
        }
        guard let version,
              let source = CGImageSourceCreateWithURL(
                resolvedURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary
              ),
              let size = try? ImageAssetValidator.pixelSize(of: source, at: resolvedURL),
              Int(size.width).isMultiple(of: columns), Int(size.height).isMultiple(of: rows),
              let image = PreviewImageDecoder.decode(
                source, size: size, target: pixelSize, columns: columns, rows: rows,
                byteLimit: min(byteLimit, 32 * 1024 * 1024)
              ) else { return nil }
        let entry = Entry(
            url: resolvedURL, version: version, columns: columns, rows: rows,
            requestedSize: pixelSize, image: image
        )
        guard entry.cost <= byteLimit else { return image }
        while bytes > byteLimit - entry.cost {
            bytes -= entries.removeFirst().cost
        }
        entries.append(entry)
        bytes += entry.cost
        return image
    }
}

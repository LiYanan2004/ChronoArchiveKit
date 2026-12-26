#if canImport(Darwin)
@testable import ChronoArchiveKit
import CoreGraphics
import Foundation
import Testing

struct PreviewImageCacheTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
    }

    @Test func fileVersionAndSymbolicLinks() throws {
        let cache = PreviewImageCache()
        let url = temporaryFile()
        let link = temporaryFile()
        let manager = FileManager.default
        defer {
            try? manager.removeItem(at: link)
            try? manager.removeItem(at: url)
        }
        let size = CGSize(width: 16, height: 16)
        let layer = try ChronoVectorRenderer.renderRoundedRectMaskLayer(size: size, cornerRadius: 0)
        try layer.pngData.write(to: url)
        try manager.createSymbolicLink(at: link, withDestinationURL: url)
        let first = try #require(cache.image(at: url, pixelSize: size))
        #expect(first.width == 16)
        #expect(cache.image(at: link, pixelSize: size) === first)
        let timestamp = Date(timeIntervalSince1970: 1_000_000)
        try manager.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path)
        let updated = try #require(cache.image(at: url, pixelSize: size))
        #expect(updated !== first)
        try layer.pngData.write(to: url, options: .atomic)
        try manager.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path)
        let replaced = try #require(cache.image(at: link, pixelSize: size))
        #expect(replaced !== updated)
        try manager.removeItem(at: url)
        #expect(cache.image(at: link, pixelSize: size) == nil)
    }

    @Test func evictsLeastRecentlyUsedImage() throws {
        let urls = [temporaryFile(), temporaryFile(), temporaryFile()]
        defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
        let layer = try ChronoVectorRenderer.renderRoundedRectMaskLayer(
            size: CGSize(width: 16, height: 16), cornerRadius: 0
        )
        for url in urls { try layer.pngData.write(to: url) }
        let sample = try #require(PreviewImageCache().image(at: urls[0], pixelSize: layer.pixelSize))
        let cache = PreviewImageCache(byteLimit: 2 * sample.bytesPerRow * sample.height)
        let first = try #require(cache.image(at: urls[0], pixelSize: layer.pixelSize))
        let second = try #require(cache.image(at: urls[1], pixelSize: layer.pixelSize))
        #expect(cache.image(at: urls[0], pixelSize: layer.pixelSize) === first)
        _ = try #require(cache.image(at: urls[2], pixelSize: layer.pixelSize))
        #expect(cache.image(at: urls[0], pixelSize: layer.pixelSize) === first)
        let reloaded = try #require(cache.image(at: urls[1], pixelSize: layer.pixelSize))
        #expect(reloaded !== second)
    }

    @Test func oversizedAtlasKeepsGridWhenThumbnailDimensionsAreRounded() throws {
        let atlas = try ChronoVectorRenderer.renderRoundedRectMaskLayer(
            size: CGSize(width: 120, height: 80), cornerRadius: 0
        )
        let url = temporaryFile()
        try atlas.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let target = CGSize(width: 12, height: 12)
        let cache = PreviewImageCache(byteLimit: 16 * 1024)
        let image = try #require(cache.image(at: url, pixelSize: target, columns: 3, rows: 2))
        #expect(image.width == 36)
        #expect(image.height == 24)
        #expect(cache.image(at: url, pixelSize: target, columns: 3, rows: 2) === image)
        let insufficient = PreviewImageCache(byteLimit: 23)
        #expect(insufficient.image(at: url, pixelSize: target, columns: 3, rows: 2) == nil)
    }

    @Test func backgroundRendererUsesAuthorizedAsset() async throws {
        let url = temporaryFile()
        let layer = try ChronoVectorRenderer.renderRoundedRectMaskLayer(
            size: CGSize(width: 16, height: 16), cornerRadius: 0
        )
        try layer.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoder = JSONDecoder()
        decoder.userInfo[.chronoImageDecodingPolicy] = ChronoImageDecodingPolicy.assets(["asset://mask": url])
        let template = """
        {"designWidth":16,"designHeight":16,"hasTransparentBackground":true,
         "nodes":[{"type":"image","url":"asset://mask","x":0,"y":0,"width":16,"height":16}]}
        """
        let document = try decoder.decode(ChronoDocument.self, from: Data(template.utf8))
        let input = PreviewFrameRenderer.Input(
            document: document, canvasSize: CGSize(width: 16, height: 16), isDark: false, pressedHotspotIndex: nil
        )
        let renderer = PreviewFrameRenderer()
        let frame = await renderer.render(input, at: 0)
        let image = try #require(frame?.image)
        let pixels = try #require(image.dataProvider?.data as Data?)
        #expect(pixels[image.height / 2 * image.bytesPerRow + image.width / 2 * 4 + 3] == 255)
    }

    @Test(arguments: [16 * 1024, 64 * 1024 * 1024])
    func downsampledAtlasIsReusedAcrossFrames(byteLimit: Int) throws {
        let atlas = try ChronoVectorRenderer.renderStaticBatchLayer(
            nodes: [
                .roundedRect(.init(x: 0, y: 0, width: 20, height: 20, cornerRadius: 0, fill: "#FF0000")),
                .roundedRect(.init(x: 20, y: 0, width: 20, height: 20, cornerRadius: 0, fill: "#00FF00")),
                .roundedRect(.init(x: 0, y: 20, width: 20, height: 20, cornerRadius: 0, fill: "#0000FF"))
            ],
            canvasSize: CGSize(width: 40, height: 40), isDark: false
        )
        let url = temporaryFile()
        try atlas.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = PreviewImageCache(byteLimit: byteLimit)
        let frame = CGRect(x: 0, y: 0, width: 5, height: 5)
        let document = ChronoDocument(
            id: "cache", title: "Cache", designWidth: 5, designHeight: 5, hasTransparentBackground: true
        ) {
            ChronoNode.animatedImage(url, frame: frame, columns: 2, rows: 2, duration: 4)
        }
        let target = CGSize(width: 15, height: 15)
        let cached = try #require(cache.image(at: url, pixelSize: target, columns: 2, rows: 2))
        #expect(cached.width == 30 && cached.height == 30)
        let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [0, 0, 0, 0]]
        for (index, color) in colors.enumerated() {
            let preview = ChronoVectorRenderer.renderCompositePreview(
                document: document, canvasSize: frame.size, isDark: false,
                previewTime: Double(index) + 0.5, pressedHotspotIndex: nil, imageCache: cache
            )
            let image = try #require(preview.image)
            let pixels = try #require(image.dataProvider?.data as Data?)
            for offset in [0, (image.height - 1) * image.bytesPerRow + (image.width - 1) * 4] {
                #expect(Array(pixels[offset..<(offset + 4)]) == color)
            }
            #expect(cache.image(at: url, pixelSize: target, columns: 2, rows: 2) === cached)
        }
    }
}
#endif

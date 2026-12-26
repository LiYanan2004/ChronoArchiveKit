#if canImport(Darwin)
import ChronoArchiveCore
import ChronoArchiveKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

struct ImageAssetValidationTests {
    private let frame = CGRect(x: 0, y: 0, width: 20, height: 10)

    private func compile(_ node: ChronoNode) throws {
        let document = ChronoDocument(id: "image", title: "Image", designWidth: 100, designHeight: 100) {
            node
        }
        _ = try ChronoArchiveCompiler.compile(document: document)
    }

    @Test func invalidParametersTakePrecedenceOverMissingFile() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let negative = CGRect(x: 0, y: 0, width: -1, height: 2)
        #expect(throws: ChronoArchiveError.invalidImageFrame) {
            try compile(.image(missing, frame: negative))
        }
        #expect(throws: ChronoArchiveError.invalidImageFrame) {
            try compile(.animatedImage(missing, frame: negative, columns: 2, rows: 1, duration: 1))
        }
        #expect(throws: ChronoArchiveError.invalidImageGrid) {
            try compile(.animatedImage(missing, frame: frame, columns: 0, rows: 1, duration: 1))
        }
        #expect(throws: ChronoArchiveError.invalidAnimationDuration) {
            try compile(.animatedImage(missing, frame: frame, columns: 2, rows: 1, duration: 0))
        }
    }

    @Test func reportsActualDimensionsForUnevenGrid() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        let layer = try ChronoVectorRenderer.renderRoundedRectMaskLayer(size: frame.size, cornerRadius: 0)
        try layer.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let mismatch = ChronoArchiveError.imageGridMismatch(
            columns: 3, rows: 1, width: Int(layer.pixelSize.width), height: Int(layer.pixelSize.height)
        )
        #expect(throws: mismatch) {
            try compile(.animatedImage(url, frame: frame, columns: 3, rows: 1, duration: 1))
        }
    }

    @Test(arguments: 1...8)
    func jpegOrientation(_ orientation: Int) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let layer = try ChronoVectorRenderer.renderRoundedRectMaskLayer(size: frame.size, cornerRadius: 0)
        let source = try #require(CGImageSourceCreateWithData(layer.pngData as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let destination = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        let nodes: [ChronoNode] = [
            .image(url, frame: frame),
            .animatedImage(url, frame: frame, columns: 2, rows: 1, duration: 1)
        ]
        for node in nodes {
            if orientation == 1 {
                try compile(node)
            } else {
                let error = ChronoArchiveError.unsupportedImageOrientation(url.resolvingSymlinksInPath(), orientation)
                #expect(throws: error) { try compile(node) }
            }
            let document = ChronoDocument(
                id: "orientation", title: "Orientation", designWidth: 20, designHeight: 10,
                hasTransparentBackground: true
            ) { node }
            let preview = ChronoVectorRenderer.renderCompositePreview(
                document: document, canvasSize: frame.size, isDark: false
            )
            let rendered = try #require(preview.image)
            let pixels = try #require(rendered.dataProvider?.data as Data?)
            let centerAlpha = pixels[(rendered.height / 2) * rendered.bytesPerRow + (rendered.width / 2) * 4 + 3]
            #expect(centerAlpha == (orientation == 1 ? 255 : 0))
        }
    }
}
#endif

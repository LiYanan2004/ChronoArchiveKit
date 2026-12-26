#if canImport(Darwin)
@testable import ChronoArchiveKit
import CoreGraphics
import Foundation
import Testing

struct ChronoVectorPreviewTests {
    private let canvasSize = CGSize(width: 338, height: 158)

    @Test func clippedButtonsExposeOnlyVisibleHotspots() {
        let document = ChronoDocument(id: "clip", title: "Clip") {
            ChronoNode.effectGroup(x: 10, y: 20, width: 50, height: 40, clipToBounds: true) {
                ChronoNode.linkButton(.init(x: 60, y: 0, width: 40, height: 20, label: "Hidden", url: "app://hidden"))
                ChronoNode.linkButton(.init(x: 30, y: 0, width: 40, height: 20, label: "Visible", url: "app://visible"))
            }
        }
        let preview = ChronoVectorRenderer.renderCompositePreview(document: document, canvasSize: canvasSize, isDark: false)
        #expect(preview.hotspots.map(\.frame) == [CGRect(x: 40, y: 20, width: 20, height: 20)])
    }

    @Test(arguments: [10.0, 29.97, 30.0, 60.0])
    func transparentSpriteFrameRevealsBackdrop(frameRate: Double) throws {
        let expectedDuration = 2.0 / frameRate
        let atlas = try ChronoVectorRenderer.renderStaticBatchLayer(
            nodes: [.roundedRect(.init(x: 0, y: 0, width: 20, height: 20, cornerRadius: 0, fill: "#FF0000"))],
            canvasSize: CGSize(width: 40, height: 20), isDark: false
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try atlas.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let document = ChronoDocument(id: "sprite", title: "Sprite") {
            ChronoNode.roundedRect(.init(x: 10, y: 20, width: 20, height: 20, cornerRadius: 0, fill: "#0000FF"))
            ChronoNode.animatedImage(
                url, frame: CGRect(x: 10, y: 20, width: 20, height: 20), columns: 2, rows: 1,
                duration: expectedDuration
            )
        }
        func pixel(at time: TimeInterval) throws -> [UInt8] {
            let preview = ChronoVectorRenderer.renderCompositePreview(
                document: document, canvasSize: canvasSize, isDark: false, previewTime: time
            )
            let image = try #require(preview.image)
            let pixels = try #require(image.dataProvider?.data as Data?)
            let offset = 90 * image.bytesPerRow + 60 * 4
            return Array(pixels[offset..<(offset + 4)])
        }
        #expect(ChronoVectorRenderer.hasAnimatedEffects(document))
        #expect(abs(ChronoVectorRenderer.preferredFrameRate(document) - frameRate) < 1e-10)
        for index in 0..<6 {
            let time = (Double(index) + 0.5) / frameRate
            let expected: [UInt8] = index.isMultiple(of: 2) ? [255, 0, 0, 255] : [0, 0, 255, 255]
            #expect(try pixel(at: time) == expected)
        }
        let report = try ChronoArchiveCompiler.compile(document: document)
        let animation = DisplayListArchiveBuilder.encodeCodableAnimation(
            .infiniteLinear(duration: expectedDuration)
        )
        #expect(report.archiveData.range(of: animation) != nil)
        let curve = try #require(ChronoProtobufReader.decodeFields(from: animation)?.first)
        guard case .lengthDelimited(let payload) = curve.value else {
            Issue.record("Missing animation curve")
            return
        }
        let duration = try #require(ChronoProtobufReader.decodeFields(from: payload)?.first?.value)
        #expect(duration == .fixed64(expectedDuration.bitPattern))
    }
}
#endif

import CoreGraphics
import Foundation

/// Serializes rendering and confines the mutable image cache to one preview.
actor PreviewFrameRenderer {
    struct Input: Equatable, Sendable {
        let document: ChronoDocument
        let canvasSize: CGSize
        var liveActivitySurface: ChronoLiveActivitySurface?
        let isDark: Bool
        let pressedHotspotIndex: Int?
    }

    struct Frame: Sendable {
        let input: Input
        let image: CGImage?
        let hotspots: [ChronoVectorRenderer.HotspotOverlay]
    }

    private let imageCache = PreviewImageCache()

    func render(_ input: Input, at time: TimeInterval) -> Frame? {
        guard !Task.isCancelled else { return nil }
        if let surface = input.liveActivitySurface {
            let result = ChronoVectorRenderer.renderLiveActivityPreview(
                document: input.document,
                surface: surface,
                targetSize: input.canvasSize,
                isDark: input.isDark,
                previewTime: time,
                pressedHotspotIndex: input.pressedHotspotIndex,
                imageCache: imageCache
            )
            return Frame(input: input, image: result.image, hotspots: result.hotspots)
        }
        let result = ChronoVectorRenderer.renderCompositePreview(
            document: input.document,
            canvasSize: input.canvasSize,
            isDark: input.isDark,
            previewTime: time,
            pressedHotspotIndex: input.pressedHotspotIndex,
            imageCache: imageCache
        )
        return Frame(input: input, image: result.image, hotspots: result.hotspots)
    }
}

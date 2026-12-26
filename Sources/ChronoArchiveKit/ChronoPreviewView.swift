#if canImport(SwiftUI)
import SwiftUI

// MARK: - ChronoPreviewView

/// Cross-platform SwiftUI live widget preview supporting automatic animation playback and interactive hotspot testing.
public struct ChronoPreviewView: View {
    public var document: ChronoDocument
    public var family: ChronoWidgetFamily
    public var cornerRadius: CGFloat
    public var colorSchemeOverride: ColorScheme?
    public var minimumAnimationInterval: TimeInterval
    public var onTapHotspot: ((URL) -> Void)?

    @Environment(\.colorScheme) private var environmentColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressedHotspotIndex: Int?
    @State private var renderer = PreviewFrameRenderer()
    @State private var frame: PreviewFrameRenderer.Frame?
    @State private var ticks: AsyncStream<TimeInterval>.Continuation?

    public init(
        document: ChronoDocument,
        family: ChronoWidgetFamily = .systemMedium,
        cornerRadius: CGFloat = 22,
        colorSchemeOverride: ColorScheme? = nil,
        minimumAnimationInterval: TimeInterval? = nil,
        onTapHotspot: ((URL) -> Void)? = nil
    ) {
        self.document = document
        self.family = family
        self.cornerRadius = cornerRadius
        self.colorSchemeOverride = colorSchemeOverride
        self.minimumAnimationInterval = minimumAnimationInterval
            ?? 1.0 / max(24, ChronoVectorRenderer.preferredFrameRate(document))
        self.onTapHotspot = onTapHotspot
    }

    private var effectiveDark: Bool {
        (colorSchemeOverride ?? environmentColorScheme) == .dark
    }

    public var body: some View {
        let targetPt = family.defaultPointSize
        let isAnimated = ChronoVectorRenderer.hasAnimatedEffects(document)

        Group {
            if isAnimated {
                TimelineView(.animation(minimumInterval: minimumAnimationInterval)) { context in
                    canvasBody(
                        targetPt: targetPt,
                        previewTime: context.date.timeIntervalSinceReferenceDate
                    )
                }
            } else {
                canvasBody(targetPt: targetPt, previewTime: 0)
            }
        }
        .aspectRatio(targetPt.width / max(1, targetPt.height), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func canvasBody(targetPt: CGSize, previewTime: TimeInterval) -> some View {
        let input = PreviewFrameRenderer.Input(
            document: document,
            canvasSize: targetPt,
            isDark: effectiveDark,
            pressedHotspotIndex: reduceMotion ? nil : pressedHotspotIndex
        )
        let rendered = frame?.input.document == document && frame?.input.canvasSize == targetPt ? frame : nil

        GeometryReader { geo in
            let sx = geo.size.width / max(1, targetPt.width)
            let sy = geo.size.height / max(1, targetPt.height)

            ZStack(alignment: .topLeading) {
                if let cgImage = rendered?.image {
                    Image(decorative: cgImage, scale: ChronoVectorRenderer.renderScale)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Color.secondary.opacity(0.15)
                }

                if let onTapHotspot, let rendered {
                    ForEach(Array(rendered.hotspots.enumerated()), id: \.offset) { index, hotspot in
                        Button {
                            onTapHotspot(hotspot.url)
                        } label: {
                            Color.white.opacity(0.001)
                        }
                        .buttonStyle(HotspotButtonStyle(index: index, pressedIndex: $pressedHotspotIndex))
                        .frame(
                            width: max(1, hotspot.frame.width * sx),
                            height: max(1, hotspot.frame.height * sy)
                        )
                        .offset(
                            x: hotspot.frame.minX * sx,
                            y: hotspot.frame.minY * sy
                        )
                        .accessibilityLabel(hotspot.label)
                    }
                }
            }
        }
        .onChange(of: previewTime) { _, time in ticks?.yield(time) }
        .task(id: input) {
            // Drop obsolete ticks while a large image is decoding, keeping the current render alive.
            let (times, continuation) = AsyncStream<TimeInterval>.makeStream(bufferingPolicy: .bufferingNewest(1))
            ticks = continuation
            defer { continuation.finish() }
            continuation.yield(previewTime)
            for await time in times {
                guard let next = await renderer.render(input, at: time), !Task.isCancelled else { return }
                frame = next
            }
        }
    }

    private struct HotspotButtonStyle: ButtonStyle {
        let index: Int
        @Binding var pressedIndex: Int?

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .onChange(of: configuration.isPressed) { _, isPressed in
                    if isPressed {
                        pressedIndex = index
                    } else if pressedIndex == index {
                        pressedIndex = nil
                    }
                }
                .onDisappear {
                    if pressedIndex == index { pressedIndex = nil }
                }
        }
    }
}

#Preview("Widget preview") {
    let document = ChronoDocument(id: "preview", title: "Preview") {
        ChronoNode.roundedRect(.init(x: 24, y: 24, width: 290, height: 110, cornerRadius: 16, fill: "#3879DC"))
    }
    VStack {
        ChronoPreviewView(document: document, colorSchemeOverride: .light)
        ChronoPreviewView(document: document, colorSchemeOverride: .dark)
    }
}
#endif

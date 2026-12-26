import ChronoArchiveCore
import Foundation

extension ChronoNode.AnimatedImageNode {
    func encodeDisplayList(
        pixelSize: CGSize,
        writer: ChronoArchiveWriter,
        identityCounter: inout UInt32
    ) throws -> Data {
        let bounds = CGRect(origin: .zero, size: frame.size)
        let atlasIndex = try writer.addAttachment(contentsOf: url)
        let animation = ChronoAnimationSpec.infiniteLinear(duration: duration)

        func nextIdentity() -> UInt32 {
            identityCounter &+= 1
            return identityCounter
        }

        func rectangle() -> Data {
            DisplayListArchiveBuilder.encodeColorFillItem(color: .white, frame: bounds, identity: nextIdentity())
        }

        // Every mask runs on the same undelayed loop. Threshold the mask separately
        // from the artwork to preserve translucent pixels within the active tile.
        func masked(_ child: Data, at boundary: Int, appearing: Bool) -> Data {
            // Keep the outgoing tile behind the incoming tile while its mask reaches full opacity.
            let exitDelay: Float = overlapsFrames && !appearing ? 0.5 : 0
            let phase = (Float(boundary) + exitDelay) / Float(frameCount)
            let ramp = DisplayListArchiveBuilder.encodeOpacityAnimationItem(
                fromOpacity: 0, toOpacity: 1,
                animation: animation, childItems: [rectangle()], frame: bounds, identity: nextIdentity()
            )
            // Composite the ramp first so the filter sees the animated opacity.
            let composite = DisplayListArchiveBuilder.encodeCompositingGroupItem(
                childItems: [ramp],
                frame: bounds,
                identity: nextIdentity()
            )
            let gate = DisplayListArchiveBuilder.encodeAlphaThresholdFilterItem(
                threshold: phase, color: .white,
                childItems: [composite], frame: bounds, identity: nextIdentity()
            )
            // A threshold tie can yield half coverage. Assign that sample to the
            // incoming tile before inverting the same coverage for the outgoing tile.
            let stepped = DisplayListArchiveBuilder.encodeAlphaThresholdFilterItem(
                threshold: 0.25, color: .white, childItems: [gate], frame: bounds, identity: nextIdentity()
            )
            let mask = appearing ? stepped : DisplayListArchiveBuilder.encodeInvertedAlphaItem(
                childItems: [stepped], frame: bounds, identity: nextIdentity()
            )
            return DisplayListArchiveBuilder.encodeMaskItem(
                maskItems: [mask], childItems: [child],
                frame: bounds, identity: nextIdentity()
            )
        }

        var children: [Data] = []
        for index in 0..<frameCount {
            let tile = frame(index: index)
            var item = DisplayListArchiveBuilder.encodeImageItem(
                pngAttachmentIndex: atlasIndex,
                scale: pixelSize.width / tile.frame.width,
                pixelSize: pixelSize,
                frame: tile.frame,
                identity: nextIdentity()
            )
            if index > 0 {
                item = masked(item, at: index, appearing: true)
            }
            if index + 1 < frameCount {
                item = masked(item, at: index + 1, appearing: false)
            }
            children.append(item)
        }
        return DisplayListArchiveBuilder.encodeMaskItem(
            maskItems: [rectangle()], childItems: children,
            frame: frame, identity: nextIdentity()
        )
    }
}

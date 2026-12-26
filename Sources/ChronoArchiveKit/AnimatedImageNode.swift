import ChronoArchiveCore
import Foundation

extension ChronoNode {
    public struct AnimatedImageNode: Codable, Sendable, Equatable {
        public var url: URL
        public var frame: CGRect
        public var columns: Int
        public var rows: Int
        public var duration: TimeInterval
        /// Keeps the previous tile underneath the next for half a frame. Use for video
        /// with a fixed opaque picture area, since transparent pixels reveal the prior tile.
        public var overlapsFrames: Bool

        public init(
            url: URL,
            frame: CGRect,
            columns: Int,
            rows: Int,
            duration: TimeInterval,
            overlapsFrames: Bool = false
        ) {
            self.url = url
            self.frame = frame
            self.columns = columns
            self.rows = rows
            self.duration = duration
            self.overlapsFrames = overlapsFrames
        }

        private enum CodingKeys: String, CodingKey {
            case columns, rows, duration, overlapsFrames
        }

        public init(from decoder: any Decoder) throws {
            let image = try ImageNode(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(
                url: image.url,
                frame: image.frame,
                columns: container.decode(Int.self, forKey: .columns),
                rows: container.decode(Int.self, forKey: .rows),
                duration: container.decode(TimeInterval.self, forKey: .duration),
                overlapsFrames: container.decodeIfPresent(Bool.self, forKey: .overlapsFrames) ?? false
            )
        }

        public func encode(to encoder: any Encoder) throws {
            try ImageNode(url: url, frame: frame).encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(columns, forKey: .columns)
            try container.encode(rows, forKey: .rows)
            try container.encode(duration, forKey: .duration)
            if overlapsFrames {
                try container.encode(true, forKey: .overlapsFrames)
            }
        }

        public var frameCount: Int {
            guard columns > 0, rows > 0, columns <= Int.max / rows else { return 0 }
            return columns * rows
        }

        public var framesPerSecond: Double { Double(frameCount) / duration }

        var isValid: Bool { validationError == nil }

        var validationError: ChronoArchiveError? {
            guard url.isFileURL else { return .invalidImageFile(url) }
            guard frameCount > 0 else { return .invalidImageGrid }
            guard duration.isFinite, duration > 0, framesPerSecond.isFinite else {
                return .invalidAnimationDuration
            }
            guard ImageNode(url: url, frame: frame).isValid,
                  (frame.width * CGFloat(columns)).isFinite,
                  (frame.height * CGFloat(rows)).isFinite else { return .invalidImageFrame }
            return nil
        }

        func fits(pixelSize: CGSize) -> Bool {
            isValid && pixelSize.width >= CGFloat(columns) && pixelSize.height >= CGFloat(rows)
                && pixelSize.width.truncatingRemainder(dividingBy: CGFloat(columns)) == 0
                && pixelSize.height.truncatingRemainder(dividingBy: CGFloat(rows)) == 0
        }

        func frame(at time: TimeInterval) -> ImageNode {
            frame(index: frameIndex(at: time))
        }

        func frameIndex(at time: TimeInterval) -> Int {
            let cycles = max(0, time) / duration
            guard cycles.isFinite, frameCount > 0 else { return 0 }
            let phase = cycles - cycles.rounded(.down)
            return min(Int(phase * Double(frameCount)), frameCount - 1)
        }

        func frame(index: Int) -> ImageNode {
            ImageNode(url: url, frame: CGRect(
                x: -CGFloat(index % columns) * frame.width,
                y: -CGFloat(index / columns) * frame.height,
                width: CGFloat(columns) * frame.width,
                height: CGFloat(rows) * frame.height
            ))
        }
    }
}

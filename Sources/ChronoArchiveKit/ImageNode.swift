import Foundation

extension ChronoNode {
    public struct ImageNode: Codable, Sendable, Equatable {
        public var url: URL
        public var frame: CGRect

        public init(url: URL, frame: CGRect) {
            self.url = url
            self.frame = frame
        }

        private enum CodingKeys: String, CodingKey {
            case url, x, y, width, height
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let reference = try container.decode(URL.self, forKey: .url)
            let policy = decoder.userInfo[.chronoImageDecodingPolicy] as? ChronoImageDecodingPolicy
            url = try (policy ?? .assets([:])).resolve(reference)
            frame = try CGRect(
                x: container.decode(CGFloat.self, forKey: .x),
                y: container.decode(CGFloat.self, forKey: .y),
                width: container.decode(CGFloat.self, forKey: .width),
                height: container.decode(CGFloat.self, forKey: .height)
            )
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(url, forKey: .url)
            try container.encode(frame.origin.x, forKey: .x)
            try container.encode(frame.origin.y, forKey: .y)
            try container.encode(frame.size.width, forKey: .width)
            try container.encode(frame.size.height, forKey: .height)
        }

        var isValid: Bool {
            url.isFileURL && frame.origin.x.isFinite && frame.origin.y.isFinite
                && frame.size.width.isFinite && frame.size.width > 0
                && frame.size.height.isFinite && frame.size.height > 0
        }
    }
}

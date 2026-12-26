#if canImport(Darwin)
@testable import ChronoArchiveKit
import Foundation
import Testing

struct AnimatedImageTests {
    private func sprite(url: URL) -> ChronoNode {
        .animatedImage(
            url, frame: CGRect(x: 1, y: 2, width: 10, height: 20),
            columns: 3, rows: 2, duration: 0.2
        )
    }

    private func roundTrip(_ node: ChronoNode) throws -> ChronoNode {
        let decoder = JSONDecoder()
        decoder.userInfo[.chronoImageDecodingPolicy] = ChronoImageDecodingPolicy.trustedFileURLs
        return try decoder.decode(ChronoNode.self, from: JSONEncoder().encode(node))
    }

    @Test func rowMajorPlaybackSurvivesCodingAndScaling() throws {
        let url = URL(fileURLWithPath: "/tmp/atlas.png")
        let original = sprite(url: url)
        let decoded = try roundTrip(original)
        #expect(decoded == original)
        guard case .animatedImage(let sheet) = decoded.scaled(sx: 2, sy: 3) else {
            Issue.record("Expected a sprite sheet")
            return
        }
        #expect(sheet.url == url)
        #expect(sheet.frame == CGRect(x: 2, y: 6, width: 20, height: 60))
        #expect(sheet.frameCount == 6)
        #expect(sheet.duration == 0.2)
        #expect(sheet.framesPerSecond == 30)
        for index in 0..<18 {
            let tile = sheet.frame(at: (Double(index) + 0.5) / 30)
            #expect(tile.url == url)
            #expect(tile.frame == CGRect(
                x: -(index % 3) * 20, y: -(index % 6 / 3) * 60,
                width: 60, height: 120
            ))
        }
    }

    @Test(arguments: [false, true])
    func encodedMasksShareOneLoopAndRespectFrameOverlap(overlapsFrames: Bool) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        let atlas = try ChronoVectorRenderer.renderRoundedRectMaskLayer(
            size: CGSize(width: 6, height: 8), cornerRadius: 0
        )
        try atlas.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        guard case .animatedImage(var sheet) = sprite(url: url) else {
            Issue.record("Expected a sprite sheet")
            return
        }
        sheet.overlapsFrames = overlapsFrames
        #expect(try roundTrip(.animatedImage(sheet)) == .animatedImage(sheet))
        var identity: UInt32 = 0
        let writer = ChronoArchiveWriter()
        let item = try sheet.encodeDisplayList(
            pixelSize: atlas.pixelSize, writer: writer, identityCounter: &identity
        )
        #expect(writer.attachmentCount == 1)
        func message(_ data: Data, _ path: UInt64...) throws -> Data {
            try path.reduce(data) { payload, tag in
                let fields = try #require(ChronoProtobufReader.decodeFields(from: payload))
                return try #require(fields.compactMap { field -> Data? in
                    guard field.tag == tag, case .lengthDelimited(let value) = field.value else { return nil }
                    return value
                }.first)
            }
        }
        func verifyRectangle(_ rectangle: Data) throws {
            let bounds = CGRect(origin: .zero, size: sheet.frame.size)
            #expect(try message(rectangle, 1, 1, 1) == DisplayListArchiveBuilder.encodeResolvedColor(.white))
            #expect(try message(rectangle, 3) == DisplayListArchiveBuilder.encodeRect(bounds))
        }
        try verifyRectangle(message(item, 2, 1, 6, 1, 1))
        let list = try message(item, 2, 2)
        let tiles = try #require(ChronoProtobufReader.decodeFields(from: list))
        #expect(tiles.count == sheet.frameCount)
        let loop = DisplayListArchiveBuilder.encodeCodableAnimation(.infiniteLinear(duration: sheet.duration))
        for (index, tile) in tiles.enumerated() {
            guard case .lengthDelimited(var child) = tile.value else {
                Issue.record("Missing tile")
                continue
            }
            // The outer mask hides the tile at its end. The inner mask reveals it at its start.
            for appearing in [false, true] {
                let boundary = appearing ? index : index + 1
                guard boundary > 0 && boundary < sheet.frameCount else { continue }
                let coverage = try message(child, 2, 1, 6, 1, 1)
                let stepped: Data
                if appearing {
                    stepped = coverage
                } else {
                    let matrix = try message(coverage, 2, 1, 9, 4)
                    let coefficients = try #require(ChronoProtobufReader.decodeFields(from: matrix))
                    #expect(coefficients.map(\.tag) == [19, 20])
                    #expect(coefficients.compactMap { $0.value.floatValue } == [-1, 1])
                    stepped = try message(coverage, 2, 2, 1)
                }
                let stepFilter = try message(stepped, 2, 1, 9, 21)
                let stepFields = try #require(ChronoProtobufReader.decodeFields(from: stepFilter))
                let cutoff = try #require(stepFields.first { $0.tag == 2 }?.value.floatValue)
                #expect(cutoff == 0.25)
                let mask = try message(stepped, 2, 2, 1)
                let filter = try message(mask, 2, 1, 9, 21)
                let fields = try #require(ChronoProtobufReader.decodeFields(from: filter))
                let threshold = fields.first { $0.tag == 2 }?.value.floatValue ?? 0.5
                let phase = CGFloat(boundary) / CGFloat(sheet.frameCount)
                let overlap = overlapsFrames ? 0.5 / CGFloat(sheet.frameCount) : 0
                let expected = appearing ? phase : phase + overlap
                #expect(abs(threshold - expected) < 0.000001)
                let composite = try message(mask, 2, 2, 1)
                #expect(try message(composite, 2, 1, 2).isEmpty)
                try verifyRectangle(message(composite, 2, 2, 1, 2, 2, 1))
                let ramp = try message(composite, 2, 2, 1, 2, 1, 11, 4)
                #expect(try message(ramp, 3) == loop)
                #expect(try message(ramp, 2).isEmpty)
                child = try message(child, 2, 2, 1)
            }
            #expect(ChronoProtobufReader.decodeFields(from: child)?.first?.tag == 1)
        }
    }

    @Test func invalidInputsFailBeforeArchiving() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        let atlas = try ChronoVectorRenderer.renderRoundedRectMaskLayer(
            size: CGSize(width: 6, height: 8), cornerRadius: 0
        )
        try atlas.pngData.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        func compile(_ node: ChronoNode) throws {
            let document = ChronoDocument(id: "validation", title: "Validation") { node }
            _ = try ChronoArchiveCompiler.compile(document: document)
        }
        let valid = sprite(url: url)
        try compile(valid)
        guard case .animatedImage(let sheet) = valid else {
            Issue.record("Expected a sprite sheet")
            return
        }
        for keyPath in [\ChronoNode.AnimatedImageNode.columns, \.rows] {
            var invalid = sheet
            invalid[keyPath: keyPath] = 0
            #expect(throws: ChronoArchiveError.self) { try compile(.animatedImage(invalid)) }
        }
        for duration in [0, -1, TimeInterval.nan, .infinity, -.infinity] {
            var invalid = sheet
            invalid.duration = duration
            #expect(throws: ChronoArchiveError.self) { try compile(.animatedImage(invalid)) }
        }
        var overflow = sheet
        overflow.columns = Int.max
        #expect(throws: ChronoArchiveError.self) { try compile(.animatedImage(overflow)) }
        var mismatched = sheet
        mismatched.columns = 5
        #expect(throws: ChronoArchiveError.self) { try compile(.animatedImage(mismatched)) }
        mismatched = sheet
        mismatched.rows = 3
        #expect(throws: ChronoArchiveError.self) { try compile(.animatedImage(mismatched)) }
        try Data("invalid image".utf8).write(to: url)
        #expect(throws: ChronoArchiveError.self) { try compile(valid) }
    }
}
#endif

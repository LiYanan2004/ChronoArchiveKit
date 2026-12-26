#if canImport(Darwin)
import ChronoArchiveKit
import Foundation
import Testing

struct ImageNodeCodingTests {
    private let url = URL(fileURLWithPath: "/tmp/atlas.png")
    private let frame = CGRect(x: -2.5, y: 3, width: 40, height: 50.5)

    @Test func publicImageInitializerAndFlatJSON() throws {
        let image = ChronoNode.ImageNode(url: url, frame: frame)
        let node = ChronoNode.image(image)
        #expect(node == ChronoNode.image(url, frame: frame))
        try verifyJSON(node, expected: """
            {"type":"image","url":"file:///tmp/atlas.png","x":-2.5,"y":3,"width":40,"height":50.5}
            """)
    }

    @Test func publicAnimatedImageInitializerAndFlatJSON() throws {
        let image = ChronoNode.AnimatedImageNode(url: url, frame: frame, columns: 4, rows: 3, duration: 1.2)
        let node = ChronoNode.animatedImage(image)
        #expect(node == ChronoNode.animatedImage(url, frame: frame, columns: 4, rows: 3, duration: 1.2))
        try verifyJSON(node, expected: """
            {"type":"animatedImage","url":"file:///tmp/atlas.png","x":-2.5,"y":3,"width":40,"height":50.5,
             "columns":4,"rows":3,"duration":1.2}
            """)
    }

    @Test(arguments: ["nodes", "smallNodes", "largeNodes"])
    func unauthorizedImagesFailDocumentDecoding(layout: String) throws {
        let image = #"{"type":"image","url":"file:///tmp/atlas.png","x":0,"y":0,"width":1,"height":1}"#
        let group = #"{"type":"effectGroup","x":0,"y":0,"width":1,"height":1,"children":[\#(image)]}"#
        let entry = #"{"\#(layout)":[\#(group)]}"#
        for document in [entry, #"{"entries":[\#(entry)]}"#] {
            #expect(throws: ChronoImageDecodingError.unauthorizedImageURL(url)) {
                try JSONDecoder().decode(ChronoDocument.self, from: Data(document.utf8))
            }
        }
    }

    @Test func onlyHostSelectedFilesAreResolved() throws {
        let decoder = JSONDecoder()
        decoder.userInfo[.chronoImageDecodingPolicy] = ChronoImageDecodingPolicy.assets(["asset://atlas": url])
        let fixture = #"{"nodes":[{"type":"animatedImage","url":"asset://atlas","x":-2.5,"y":3,"width":40,"height":50.5,"columns":4,"rows":3,"duration":1.2}]}"#
        let document = try decoder.decode(ChronoDocument.self, from: Data(fixture.utf8))
        #expect(document.entries.first?.nodes == [.animatedImage(url, frame: frame, columns: 4, rows: 3, duration: 1.2)])
        for reference in ["file:///tmp/atlas.png", "asset://atlas/../private.png", "asset://unknown"] {
            let unauthorized = fixture.replacingOccurrences(of: "asset://atlas", with: reference)
            #expect(throws: ChronoImageDecodingError.self) {
                try decoder.decode(ChronoDocument.self, from: Data(unauthorized.utf8))
            }
        }
    }

    private func verifyJSON(_ node: ChronoNode, expected: String) throws {
        let fixture = Data(expected.utf8)
        #expect(throws: ChronoImageDecodingError.unauthorizedImageURL(url)) {
            try JSONDecoder().decode(ChronoNode.self, from: fixture)
        }
        let decoder = JSONDecoder()
        decoder.userInfo[.chronoImageDecodingPolicy] = ChronoImageDecodingPolicy.trustedFileURLs
        #expect(try decoder.decode(ChronoNode.self, from: fixture) == node)
        let encoded = try JSONEncoder().encode(node)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? NSDictionary)
        let expectedObject = try #require(JSONSerialization.jsonObject(with: fixture) as? NSDictionary)
        #expect(object == expectedObject)
    }
}
#endif

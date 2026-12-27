#if canImport(Darwin)
import ChronoArchiveCore
import ChronoArchiveKit
import Foundation
import Testing

struct TaggedLiveActivityTests {
    @Test("Tagged activity templates preserve order and both compact sizes")
    func compactLayouts() throws {
        let auxiliary = Data("""
        {
          "version":2700, "id":"session", "activityState":{"payloadID":"revision"},
          "listItem":{"archivedFamily":1, "environment":{"colorScheme":["light"]}},
          "dynamicIsland":{"environment":{"dynamicIslandCompactLayout":[0,1]}},
          "viewEntryMetadata":[
            {"viewTag":"listItem","metrics":{"bounds":[[0,0],[374,144]]}},
            {"viewTag":"dynamicIsland-compactLeading","metrics":{"bounds":[[0,0],[71,37]]}},
            {"viewTag":"dynamicIsland-compactLeading","metrics":{"bounds":[[0,0],[35,42]]}}
          ]
        }
        """.utf8)
        let writer = ChronoArchiveWriter()
        let placeholder = writer.addAttachment(Data([0]))
        let metadata = ChronoArchiveMetadata(
            stateAttachments: Array(repeating: placeholder, count: 3),
            dataAttachment: writer.addAttachment(auxiliary)
        )
        _ = writer.addAttachment(try JSONEncoder().encode(metadata))
        let archive = try writer.finalize()
        #expect(ChronoLiveActivityTemplateExtractor.isLiveActivityArchive(archive))
        let template = try #require(ChronoLiveActivityTemplateExtractor.extract(from: archive))
        #expect(template.activityID == "session")
        #expect(template.payloadID == "revision")
        let document = ChronoDocument(title: "Preview", entries: [])
        let report = try ChronoArchiveCompiler.compileLiveActivity(
            document: document, request: .matching(template: template, document: document)
        )
        let reader = try ChronoArchiveReader(data: report.archiveData)
        let result = try reader.decodeMetadata()
        let sizes = try result.stateAttachments.map {
            ChronoProtobufReader.decodeStateSize(from: try reader.attachmentData(at: $0))
        }
        #expect(sizes == [CGSize(width: 374, height: 144), CGSize(width: 71, height: 37), CGSize(width: 35, height: 42)])
        let index = try #require(result.dataAttachment)
        #expect(try reader.attachmentData(at: index) == auxiliary)
    }
}
#endif

#if canImport(Darwin)
import ChronoArchiveCore
import ChronoArchiveKit
import Foundation
import Testing

@Suite("Document backgrounds and timeline identities")
struct ChronoDocumentStateTests {
    @Test func rectangularClippingUsesNoBitmapAttachment() throws {
        func compile(clip: Bool, radius: Double?) throws -> ChronoArchiveCompiler.CompileReport {
            let document = ChronoDocument(id: "mask", title: "Mask", hasTransparentBackground: true) {
                ChronoNode.effectGroup(
                    x: 0, y: 0, width: 60, height: 40, clipCornerRadius: radius, clipToBounds: clip
                ) {
                    ChronoNode.roundedRect(.init(
                        x: 0, y: 0, width: 80, height: 60, cornerRadius: 0, fill: "#FF0000"
                    ))
                }
            }
            return try ChronoArchiveCompiler.compile(document: document)
        }
        let plain = try compile(clip: false, radius: nil)
        let clipped = try compile(clip: true, radius: nil)
        let rounded = try compile(clip: true, radius: 8)
        #expect(clipped.uniqueAttachmentCount == plain.uniqueAttachmentCount)
        #expect(rounded.uniqueAttachmentCount == clipped.uniqueAttachmentCount + 1)
        let mask = DisplayListArchiveBuilder.encodeResolvedColor(.white)
        #expect(clipped.archiveData.range(of: mask) != nil)
    }

    @Test("Legacy documents retain appearance backgrounds unless transparency is explicit")
    func appearanceBackgrounds() throws {
        let legacy = try JSONDecoder().decode(ChronoDocument.self, from: Data(#"{"nodes":[]}"#.utf8))
        #expect(legacy.hasTransparentBackground == nil)
        let defaultReport = try ChronoArchiveCompiler.compile(document: legacy)
        let defaultReader = try ChronoArchiveReader(data: defaultReport.archiveData)
        let defaultStates = try defaultReader.decodeMetadata().stateAttachments
        #expect(defaultStates.count == 2)
        #expect(defaultStates.first != defaultStates.last)

        let transparent = ChronoDocument(title: "Transparent", hasTransparentBackground: true, entries: legacy.entries)
        let encoded = try JSONEncoder().encode(transparent)
        let decoded = try JSONDecoder().decode(ChronoDocument.self, from: encoded)
        #expect(decoded.hasTransparentBackground == true)
        let transparentReport = try ChronoArchiveCompiler.compile(document: decoded)
        let transparentReader = try ChronoArchiveReader(data: transparentReport.archiveData)
        let transparentStates = try transparentReader.decodeMetadata().stateAttachments
        #expect(transparentStates.count == 2)
        #expect(transparentStates.first == transparentStates.last)
    }

    @Test("Animated entries keep distinct button and widget URL modifier identities")
    func timelineModifierIdentities() throws {
        let document = ChronoDocument(title: "Timeline", hasTransparentBackground: true, entries: {
            for index in 0..<2 {
                ChronoTimelineEntry(id: "entry-\(index)", offsetSeconds: index * 60, entryURL: "app://entry/\(index)") {
                    ChronoNode.effectGroup(
                        x: 0, y: 0, width: 100, height: 40, offsetAnimation: .init(fromX: 0, toX: 10)
                    ) {
                        ChronoNode.linkButton(.init(
                            x: 0, y: 0, width: 100, height: 40, label: "Tap",
                            url: "app://tap/\(index)", pressScale: 0.9
                        ))
                    }
                }
            }
        })
        let report = try ChronoArchiveCompiler.compile(document: document)
        #expect(report.interactiveHotspotCount == 1)
        let reader = try ChronoArchiveReader(data: report.archiveData)
        var identities: [Int] = []
        for index in reader.entries.indices {
            let payload = try reader.attachmentData(at: index)
            guard let factories = try? PropertyListSerialization.propertyList(
                from: payload, format: nil
            ) as? [[String: Any]] else { continue }
            for factory in factories {
                let identity = try #require(factory["identity"] as? [String: Int])
                identities.append(try #require(identity["value"]))
            }
        }
        #expect(identities.count == 4)
        #expect(Set(identities).count == 4)
    }
}
#endif

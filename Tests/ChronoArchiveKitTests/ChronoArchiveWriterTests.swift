import ChronoArchiveCore
import Foundation
import Testing

struct ChronoArchiveWriterTests {
    @Test func symbolicLinksShareResolvedAttachment() throws {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sourceDirectory = directory.appendingPathComponent("source")
        try fileManager.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }

        let source = sourceDirectory.appendingPathComponent("payload")
        let payload = Data([1, 2, 3])
        try payload.write(to: source)
        let fileLink = directory.appendingPathComponent("file-link")
        let directoryLink = directory.appendingPathComponent("directory-link")
        try fileManager.createSymbolicLink(at: fileLink, withDestinationURL: source)
        try fileManager.createSymbolicLink(at: directoryLink, withDestinationURL: sourceDirectory)

        let writer = ChronoArchiveWriter()
        let index = try writer.addAttachment(contentsOf: fileLink)
        #expect(try writer.addAttachment(contentsOf: source) == index)
        #expect(try writer.addAttachment(contentsOf: directoryLink.appendingPathComponent("payload")) == index)
        #expect(writer.attachmentCount == 1)
        #expect(try writer.addAttachment(contentsOf: fileLink, deduplicate: false) != index)
        try fileManager.removeItem(at: fileLink)
        let reader = try ChronoArchiveReader(data: writer.finalize())
        #expect(try reader.attachmentData(at: index) == payload)
    }

    @Test func missingAttachmentCanBeRestoredAndRetried() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let payload = Data([1, 2, 3])
        try payload.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let writer = ChronoArchiveWriter()
        writer.addAttachment(Data([4]), deduplicate: false)
        let index = try writer.addAttachment(contentsOf: fileURL)
        try FileManager.default.removeItem(at: fileURL)
        #expect(throws: (any Error).self) { try writer.finalize() }

        try payload.write(to: fileURL)
        let archive = try writer.finalize()
        let reader = try ChronoArchiveReader(data: archive)
        #expect(try reader.attachmentData(at: index) == payload)
        #expect(writer.attachmentCount == 2)
        try FileManager.default.removeItem(at: fileURL)
        #expect(try writer.finalize() == archive)
    }

    @Test(arguments: [0, 1, 4])
    func rejectsChangedFileSize(byteCount: Int) throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: 3).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let writer = ChronoArchiveWriter()
        try writer.addAttachment(contentsOf: fileURL)
        try Data(count: byteCount).write(to: fileURL)
        let expectedError = ChronoArchiveError.attachmentSizeChanged(
            fileURL.resolvedAttachmentURL, expected: 3, actual: UInt64(byteCount)
        )
        #expect(throws: expectedError) { try writer.finalize() }
    }

    @Test func inMemoryArchiveRemainsAvailableAfterFinalization() throws {
        let writer = ChronoArchiveWriter()
        writer.addAttachment(Data([1, 2]), deduplicate: false)
        let archive = try writer.finalize()
        #expect(writer.attachmentCount == 1)
        #expect(try writer.finalize() == archive)
    }
}

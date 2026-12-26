import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

// MARK: - ChronoArchiveError

/// Errors thrown while reading, validating, or compiling `.chrono-timeline` binary archives.
public enum ChronoArchiveError: LocalizedError, Sendable, Equatable {
    case invalidDataLength(Int)
    case invalidAttachmentFile(URL)
    case invalidImageFrame
    case invalidAnimationDuration
    case invalidImageGrid
    case imageGridMismatch(columns: Int, rows: Int, width: Int, height: Int)
    case invalidImageFile(URL)
    case unsupportedImageOrientation(URL, Int)
    case attachmentSizeChanged(URL, expected: UInt64, actual: UInt64)
    case unalignedArchiveSize(Int)
    case invalidMagic(UInt32)
    case invalidAttachmentTable(count: Int, tableOffset: Int)
    case attachmentOutOfBounds(index: Int, offset: Int, size: Int)
    case invalidMetadataJSON(String)
    case invalidPropertyList(String)
    case rasterizationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImageFrame:
            return "An image frame requires finite coordinates and positive, finite dimensions."
        case .invalidAnimationDuration:
            return "The loop duration must be positive and finite and produce a finite frame rate."
        case .invalidImageGrid:
            return "Expected positive column and row counts with a representable frame count."
        case .imageGridMismatch(let columns, let rows, let width, let height):
            return "The \(columns) × \(rows) grid must divide the \(width) × \(height) pixel image into equal cells."
        case .invalidImageFile(let url):
            return "Expected a readable local PNG or JPEG at \(url.lastPathComponent)."
        case .unsupportedImageOrientation(let url, let orientation):
            return "Image \(url.lastPathComponent) has orientation \(orientation). Apply the orientation to the pixels and save the image upright before archiving."
        case .invalidAttachmentFile(let url):
            return "Expected a nonempty local attachment file at \(url)."
        case .attachmentSizeChanged(let url, let expected, let actual):
            return "Attachment \(url) changed size from \(expected) to \(actual) bytes."
        case .invalidDataLength(let count):
            return "Archive data is too short (\(count) bytes; minimum is 24 bytes)."
        case .unalignedArchiveSize(let count):
            return "Archive byte count (\(count)) is not 8-byte aligned."
        case .invalidMagic(let magic):
            return String(format: "Unexpected archive trailer magic 0x%08X (expected 0xD1561A71).", magic)
        case .invalidAttachmentTable(let count, let offset):
            return "Invalid attachment directory (count=\(count), tableOffset=\(offset))."
        case .attachmentOutOfBounds(let index, let offset, let size):
            return "Attachment #\(index) slice [\(offset)..<\(offset + size)] exceeds archive bounds."
        case .invalidMetadataJSON(let detail):
            return "Failed to decode trailing archive metadata JSON: \(detail)"
        case .invalidPropertyList(let detail):
            return "Invalid binary property list payload: \(detail)"
        case .rasterizationFailed(let detail):
            return "Failed to rasterize layer bitmap: \(detail)"
        }
    }
}

// MARK: - ChronoArchiveMetadata

/// Trailing JSON metadata record stored as the final attachment of a `.chrono-timeline` archive.
public struct ChronoArchiveMetadata: Codable, Sendable, Equatable {
    public var majorVersion: Int
    public var stateAttachments: [Int]
    public var stableIDsAttachment: Int?
    public var dataAttachment: Int?
    public var archiveID: UUID
    public var deploymentVersion: Int?
    public var linkedOnVersion: Int?
    public var encodingStyle: Int?
    public var preferredBundleLanguage: String?
    public var preferredCompositionLanguage: Int?

    public init(
        majorVersion: Int = 13,
        stateAttachments: [Int],
        stableIDsAttachment: Int? = nil,
        dataAttachment: Int? = nil,
        archiveID: UUID = UUID(),
        deploymentVersion: Int? = 2,
        linkedOnVersion: Int? = nil,
        encodingStyle: Int? = nil,
        preferredBundleLanguage: String? = "en",
        preferredCompositionLanguage: Int? = 0
    ) {
        self.majorVersion = majorVersion
        self.stateAttachments = stateAttachments
        self.stableIDsAttachment = stableIDsAttachment
        self.dataAttachment = dataAttachment
        self.archiveID = archiveID
        self.deploymentVersion = deploymentVersion
        self.linkedOnVersion = linkedOnVersion
        self.encodingStyle = encodingStyle
        self.preferredBundleLanguage = preferredBundleLanguage
        self.preferredCompositionLanguage = preferredCompositionLanguage
    }
}

// MARK: - ChronoArchiveWriter

/// Pure-Swift `0xD1561A71` `.chrono-timeline` binary archive container writer.
///
/// Layout overview:
/// - `16` leading zero header bytes (`0x00 ..< 0x10`)
/// - Sequential 16-byte aligned attachment payloads
/// - Contiguous directory table of `(offset: UInt64, size: UInt64)` little-endian entries
/// - 8-byte trailer: `(attachmentCount: UInt32, magic: 0xD1561A71)`
public final class ChronoArchiveWriter {
    public static let archiveMagic: UInt32 = 0xD1561A71

    private enum AttachmentSource {
        case data(Data)
        case file(URL, size: UInt64)

        var byteCount: UInt64 {
            switch self {
            case .data(let data): return UInt64(data.count)
            case .file(_, let size): return size
            }
        }
    }

    private var sources: [AttachmentSource] = []
    private var hasFileSources = false
    #if canImport(CryptoKit)
    private var indexByDigest: [SHA256Digest: Int] = [:]
    #else
    private var indexByPayload: [Data: Int] = [:]
    #endif
    private var indexByFileURL: [URL: Int] = [:]
    private var finalizedArchive: (data: Data, count: Int)?

    public init() {}

    /// Number of unique attachment records currently stored in the archive.
    public var attachmentCount: Int {
        finalizedArchive?.count ?? sources.count
    }

    /// Appends an attachment payload (with optional content-addressed deduplication) and returns its attachment index.
    @discardableResult
    public func addAttachment(_ payload: Data, deduplicate: Bool = true) -> Int {
        precondition(finalizedArchive == nil, "Cannot append attachments after finalizing ChronoArchiveWriter.")
        #if canImport(CryptoKit)
        let digest = SHA256.hash(data: payload)
        if deduplicate, let existing = indexByDigest[digest] {
            return existing
        }
        #else
        if deduplicate, let existing = indexByPayload[payload] {
            return existing
        }
        #endif

        let index = sources.count
        sources.append(.data(payload))
        if deduplicate {
            #if canImport(CryptoKit)
            indexByDigest[digest] = index
            #else
            indexByPayload[payload] = index
            #endif
        }
        return index
    }

    /// Registers a file-backed attachment to be streamed directly into the archive on finalization
    /// without loading its contents into memory during compilation.
    @discardableResult
    public func addAttachment(contentsOf url: URL, deduplicate: Bool = true) throws -> Int {
        precondition(finalizedArchive == nil, "Cannot append attachments after finalizing ChronoArchiveWriter.")
        guard url.isFileURL else {
            throw ChronoArchiveError.invalidAttachmentFile(url)
        }
        let resolvedURL = url.resolvedAttachmentURL
        if deduplicate, let existing = indexByFileURL[resolvedURL] {
            return existing
        }
        let values = try resolvedURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let fileSize = values.fileSize, fileSize > 0 else {
            throw ChronoArchiveError.invalidAttachmentFile(resolvedURL)
        }
        let index = sources.count
        sources.append(.file(resolvedURL, size: UInt64(fileSize)))
        hasFileSources = true
        if deduplicate {
            indexByFileURL[resolvedURL] = index
        }
        return index
    }

    /// Finalizes the directory table and `0xD1561A71` trailer, returning the serialized `.chrono-timeline` data.
    /// File-backed attachments are streamed to disk. File errors propagate to the caller.
    public func finalize() throws -> Data {
        if let finalizedArchive {
            return finalizedArchive.data
        }
        if hasFileSources {
            return try finalizeMapped()
        }
        let capacity = sources.reduce(24) { $0 + 16 + ((Int($1.byteCount) + 15) & ~15) }
        var buffer = Data(capacity: capacity)
        buffer.append(Data(repeating: 0, count: 16))
        var table: [(offset: UInt64, size: UInt64)] = []
        table.reserveCapacity(sources.count)

        for index in sources.indices {
            let offset = UInt64(buffer.count)
            guard case .data(let payload) = sources[index] else {
                preconditionFailure("File attachments require mapped finalization.")
            }
            buffer.append(payload)
            sources[index] = .data(Data())
            let size = UInt64(payload.count)
            let padding = Int(((size + 15) & ~15) - size)
            if padding > 0 {
                buffer.append(Data(repeating: 0, count: padding))
            }
            table.append((offset: offset, size: size))
        }

        appendDirectoryAndTrailer(table: table, to: &buffer)
        cacheArchive(buffer)
        return buffer
    }

    /// Streams all attachments (copying file-backed payloads in 256 KiB chunks) into a temporary file,
    /// finalizes the `0xD1561A71` directory and trailer, and returns the result as memory-mapped `Data`.
    private func finalizeMapped() throws -> Data {
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("chrono-timeline")
        try Data().write(to: temporaryURL, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let output = try FileHandle(forWritingTo: temporaryURL)
        do {
            try output.write(contentsOf: Data(count: 16))
            var table: [(offset: UInt64, size: UInt64)] = []
            table.reserveCapacity(sources.count)

            for source in sources {
                let start = try output.offset()
                switch source {
                case .data(let payload):
                    try output.write(contentsOf: payload)
                case .file(let url, let expectedSize):
                    try Self.copyFile(at: url, to: output)
                    let actualSize = try output.offset() - start
                    guard actualSize == expectedSize else {
                        throw ChronoArchiveError.attachmentSizeChanged(url, expected: expectedSize, actual: actualSize)
                    }
                }
                let length = source.byteCount
                table.append((offset: start, size: length))
                let padding = Int(((length + 15) & ~15) - length)
                if padding > 0 {
                    try output.write(contentsOf: Data(count: padding))
                }
            }

            var trailer = Data(capacity: table.count * 16 + 8)
            appendDirectoryAndTrailer(table: table, to: &trailer)
            try output.write(contentsOf: trailer)
            try output.close()
        } catch {
            try? output.close()
            throw error
        }

        let mapped = try Data(contentsOf: temporaryURL, options: .alwaysMapped)
        cacheArchive(mapped)
        return mapped
    }

    private func cacheArchive(_ data: Data) {
        finalizedArchive = (data, sources.count)
        sources.removeAll()
        indexByFileURL.removeAll()
        #if canImport(CryptoKit)
        indexByDigest.removeAll()
        #else
        indexByPayload.removeAll()
        #endif
    }

    private func appendDirectoryAndTrailer(table: [(offset: UInt64, size: UInt64)], to buffer: inout Data) {
        for entry in table {
            var offLE = entry.offset.littleEndian
            var sizeLE = entry.size.littleEndian
            withUnsafeBytes(of: &offLE) { buffer.append(contentsOf: $0) }
            withUnsafeBytes(of: &sizeLE) { buffer.append(contentsOf: $0) }
        }
        var countLE = UInt32(table.count).littleEndian
        var magicLE = Self.archiveMagic.littleEndian
        withUnsafeBytes(of: &countLE) { buffer.append(contentsOf: $0) }
        withUnsafeBytes(of: &magicLE) { buffer.append(contentsOf: $0) }
    }

    private static func copyFile(at url: URL, to output: FileHandle) throws {
        let source = try FileHandle(forReadingFrom: url)
        defer { try? source.close() }
        while true {
            func copyChunk() throws -> Bool {
                guard let chunk = try source.read(upToCount: 256 * 1024), !chunk.isEmpty else {
                    return true
                }
                try output.write(contentsOf: chunk)
                return false
            }
            #if canImport(ObjectiveC)
            let finished = try autoreleasepool { try copyChunk() }
            #else
            let finished = try copyChunk()
            #endif
            if finished {
                return
            }
        }
    }
}

// MARK: - ChronoArchiveReader

/// Reader and validator for `0xD1561A71` `.chrono-timeline` binary archives.
public struct ChronoArchiveReader: Sendable {
    public struct AttachmentEntry: Sendable, Equatable {
        public let index: Int
        public let offset: Int
        public let size: Int
    }

    public let data: Data
    public let entries: [AttachmentEntry]

    /// Fast boolean check verifying 8-byte alignment and the trailing `0xD1561A71` magic word.
    public static func isValidArchive(_ data: Data) -> Bool {
        (try? ChronoArchiveReader(data: data)) != nil
    }

    public init(data: Data) throws {
        guard data.count >= 24 else {
            throw ChronoArchiveError.invalidDataLength(data.count)
        }
        guard data.count.isMultiple(of: 8) else {
            throw ChronoArchiveError.unalignedArchiveSize(data.count)
        }

        let magic: UInt32 = data.withUnsafeBytes { raw in
            UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: data.count - 4, as: UInt32.self))
        }
        guard magic == ChronoArchiveWriter.archiveMagic else {
            throw ChronoArchiveError.invalidMagic(magic)
        }

        let count: Int = data.withUnsafeBytes { raw in
            Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: data.count - 8, as: UInt32.self)))
        }
        let tableOffset = data.count - 8 - count * 16
        guard count >= 1, tableOffset >= 16 else {
            throw ChronoArchiveError.invalidAttachmentTable(count: count, tableOffset: tableOffset)
        }

        var parsed: [AttachmentEntry] = []
        parsed.reserveCapacity(count)
        try data.withUnsafeBytes { raw in
            for idx in 0..<count {
                let pos = tableOffset + idx * 16
                let offU64 = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: pos, as: UInt64.self))
                let szU64 = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: pos + 8, as: UInt64.self))
                let (endU64, overflow) = offU64.addingReportingOverflow(szU64)
                guard !overflow, offU64 >= 16, endU64 <= UInt64(tableOffset) else {
                    let clampedOff = Int(min(offU64, UInt64(Int.max)))
                    let clampedSz = Int(min(szU64, UInt64(Int.max)))
                    throw ChronoArchiveError.attachmentOutOfBounds(index: idx, offset: clampedOff, size: clampedSz)
                }
                parsed.append(AttachmentEntry(index: idx, offset: Int(offU64), size: Int(szU64)))
            }
        }

        self.data = data
        self.entries = parsed
    }

    /// Returns the raw payload slice for the attachment at `index`.
    public func attachmentData(at index: Int) throws -> Data {
        guard entries.indices.contains(index) else {
            throw ChronoArchiveError.attachmentOutOfBounds(index: index, offset: 0, size: 0)
        }
        let entry = entries[index]
        return data.subdata(in: entry.offset..<(entry.offset + entry.size))
    }

    /// Decodes the trailing `ChronoArchiveMetadata` JSON stored in the last attachment slot.
    public func decodeMetadata() throws -> ChronoArchiveMetadata {
        guard let last = entries.last else {
            throw ChronoArchiveError.invalidMetadataJSON("Archive has no attachments.")
        }
        let slice = data.subdata(in: last.offset..<(last.offset + last.size))
        do {
            return try JSONDecoder().decode(ChronoArchiveMetadata.self, from: slice)
        } catch {
            throw ChronoArchiveError.invalidMetadataJSON(error.localizedDescription)
        }
    }
}

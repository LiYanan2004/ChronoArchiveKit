import ChronoArchiveKit
import Foundation
import WidgetKit

/// The document shown on the Home Screen, shared by the app and the widget extension through their App Group.
///
/// Widget buttons change it from the extension while the app may be running, so access is file-coordinated.
enum PublishedWidget {
    static let kind = "org.openswiftuiproject.openswiftui.chronoarchivekit.example.published"
    static let urlScheme = "chronoarchive"

    private static let appGroupID = "group.org.openswiftuiproject.openswiftui.chronoarchivekit.example"

    enum StoreError: LocalizedError {
        case missingAppGroup

        var errorDescription: String? {
            "The App Group \(appGroupID) is unavailable. Check that both targets are signed with it."
        }
    }

    /// Returns `nil` when nothing has been published yet.
    static func load() throws -> ChronoDocument? {
        try coordinate(writing: false) { try read($0) }
    }

    static func save(_ document: ChronoDocument) throws {
        try coordinate(writing: true) { try write(document, to: $0) }
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }

    /// Applies a widget tap to the latest saved document, and returns it unless another widget is published.
    @discardableResult
    static func apply(_ action: ChronoVariableAction) throws -> ChronoDocument? {
        let updated = try coordinate(writing: true) { url -> ChronoDocument? in
            guard var document = try read(url), action.apply(to: &document) else { return nil }
            try write(document, to: url)
            return document
        }
        if updated != nil {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
        return updated
    }

    // MARK: File access

    private static func read(_ url: URL) throws -> ChronoDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(ChronoDocument.self, from: Data(contentsOf: url))
    }

    private static func write(_ document: ChronoDocument, to url: URL) throws {
        try JSONEncoder().encode(document).write(to: url, options: .atomic)
    }

    private static func coordinate<T>(writing: Bool, _ access: (URL) throws -> T) throws -> T {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            throw StoreError.missingAppGroup
        }
        let file = container.appendingPathComponent("published-widget.json")
        let coordinator = NSFileCoordinator()
        var result: Result<T, any Error>?
        var coordinationError: NSError?
        if writing {
            coordinator.coordinate(writingItemAt: file, options: .forReplacing, error: &coordinationError) { url in
                result = Result { try access(url) }
            }
        } else {
            coordinator.coordinate(readingItemAt: file, error: &coordinationError) { url in
                result = Result { try access(url) }
            }
        }
        guard let result else {
            throw coordinationError ?? CocoaError(.fileReadUnknown)
        }
        return try result.get()
    }
}

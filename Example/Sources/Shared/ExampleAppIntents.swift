import AppIntents
import ChronoArchiveKit
import WidgetKit

/// Counts push-ups from the Home Screen without opening the app.
///
/// `PublishedDocumentWidget` seeds this intent, so the compiler can attach it to buttons that name it.
struct AddPushUpsIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Push-Ups"
    static let description = IntentDescription("Adds 10 push-ups to today’s count.")

    func perform() async throws -> some IntentResult {
        try PublishedWidget.apply(ChronoVariableAction(documentID: "push-ups", key: "count", delta: 10))
        return .result()
    }
}

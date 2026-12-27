import ChronoArchiveSamples
import Foundation
import Observation

/// The editable samples, plus which of them is on the Home Screen.
@MainActor
@Observable
final class WidgetLibrary {
    private(set) var samples = ChronoSample.all(
        urlScheme: PublishedWidget.urlScheme,
        appIntent: String(describing: AddPushUpsIntent.self)
    )
    private(set) var publishedID: ChronoSample.ID?
    var errorMessage: String?

    func sample(id: ChronoSample.ID) -> ChronoSample? {
        samples.first { $0.id == id }
    }

    /// Picks up changes made from the Home Screen while the app was in the background.
    func refresh() {
        perform {
            guard let published = try PublishedWidget.load() else { return }
            store(published)
            publishedID = published.id
        }
    }

    func publish(_ document: ChronoDocument) {
        perform {
            try PublishedWidget.save(document)
            publishedID = document.id
        }
    }

    /// Saves an edited document, keeping variables that a widget changed while `original` was being edited.
    func save(_ edited: ChronoDocument, editedFrom original: ChronoDocument) {
        refresh()
        var document = edited
        for (key, value) in sample(id: edited.id)?.document.variables ?? [:]
        where edited.variables[key] == original.variables[key] {
            document.variables[key] = value
        }
        store(document)
        if document.id == publishedID {
            publish(document)
        }
    }

    /// Handles a tap from the Home Screen widget or an in-app preview.
    func handle(_ url: URL) {
        guard let action = ChronoVariableAction(url: url), let id = action.documentID else { return }
        perform {
            if id == publishedID, let updated = try PublishedWidget.apply(action) {
                store(updated)
            } else if var document = sample(id: id)?.document {
                action.apply(to: &document)
                store(document)
            }
        }
    }

    private func store(_ document: ChronoDocument) {
        guard let index = samples.firstIndex(where: { $0.id == document.id }) else { return }
        samples[index].document = document
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

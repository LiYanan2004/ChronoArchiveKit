import Foundation

package extension URL {
    var resolvedAttachmentURL: URL {
        resolvingSymlinksInPath().standardizedFileURL
    }
}

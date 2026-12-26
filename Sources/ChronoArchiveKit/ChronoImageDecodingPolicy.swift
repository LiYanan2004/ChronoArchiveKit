import Foundation

extension CodingUserInfoKey {
    /// Supply a `ChronoImageDecodingPolicy` to authorize image references during decoding.
    public static let chronoImageDecodingPolicy = CodingUserInfoKey(rawValue: "ChronoArchiveKit.imageDecodingPolicy")!
}

/// Decoded image nodes store the authorized file URL for both preview and compilation.
public enum ChronoImageDecodingPolicy: Sendable {
    /// Maps each encoded URL's absolute string to a file selected by the host.
    case assets([String: URL])
    /// Allows any file URL in a trusted document. Use only with trusted input.
    case trustedFileURLs

    func resolve(_ reference: URL) throws -> URL {
        switch self {
        case .assets(let assets):
            if let fileURL = assets[reference.absoluteString], fileURL.isFileURL {
                return fileURL
            }
        case .trustedFileURLs:
            if reference.isFileURL { return reference }
        }
        throw ChronoImageDecodingError.unauthorizedImageURL(reference)
    }
}

public enum ChronoImageDecodingError: Error, Equatable {
    case unauthorizedImageURL(URL)
}

import Foundation

package struct ChronoLiveActivityStateLayout: Sendable {
    package let surface: ChronoLiveActivitySurface
    package let size: CGSize
    package let isDark: Bool
    package let drawsBackground: Bool

    package init(surface: ChronoLiveActivitySurface, size: CGSize, environment: ChronoLiveActivityEnvironmentPermutation) {
        self.surface = surface
        self.size = size
        isDark = surface.isDynamicIsland || environment.isDark
        drawsBackground = environment.drawsBackground
    }
}

extension ChronoLiveActivityTemplateExtractor {
    static func taggedTemplate(
        _ template: ChronoExtractedLiveActivityTemplate, entries: [[String: Any]]?
    ) -> ChronoExtractedLiveActivityTemplate? {
        guard let entries, !entries.isEmpty,
              entries.count == template.archiveMetadata.stateAttachments.count else { return nil }
        // Compact regions have multiple bounds in the same archive. Keep the host's exact slot order.
        var result = template
        var offsets: [ChronoLiveActivitySurface: Int] = [:]
        for entry in entries {
            guard let tag = entry["viewTag"] as? String,
                  let surface = ChronoLiveActivitySurface(viewTag: tag, listItem: template.primaryLeftSurface),
                  let size = parseBoundsSize(from: entry) else { return nil }
            let offset = offsets[surface, default: 0]
            let permutations = surface.isDynamicIsland ? template.rightPermutations : template.leftPermutations
            guard permutations.indices.contains(offset) else { return nil }
            if offset == 0 {
                result.surfaceSizes[surface] = size
                result.surfaceCornerRadii[surface] = parseCornerRadius(from: entry)
            }
            result.stateLayouts.append(.init(surface: surface, size: size, environment: permutations[offset]))
            offsets[surface] = offset + 1
        }
        return result
    }
}

extension ChronoLiveActivitySurface {
    init?(viewTag: String, listItem: Self) {
        switch viewTag {
        case "listItem": self = listItem
        case "dynamicIsland-expanded": self = .dynamicIslandExpanded
        case "dynamicIsland-compactLeading": self = .dynamicIslandCompactLeading
        case "dynamicIsland-compactTrailing": self = .dynamicIslandCompactTrailing
        case "dynamicIsland-compactMinimal": self = .dynamicIslandMinimal
        default: return nil
        }
    }
}

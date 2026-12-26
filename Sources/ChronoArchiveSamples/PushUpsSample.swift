import ChronoArchiveKit
import CoreGraphics

extension ChronoSample {
    /// Large buttons that shrink while pressed, one of which can count without opening the app.
    ///
    /// Pass the type name of an intent seeded with `ChronoIntentSeedButton` as `appIntent`. Without a matching
    /// intent, the count button falls back to its URL and opens the app.
    public static func pushUps(urlScheme: String = "chronoarchive", appIntent: String? = nil) -> ChronoSample {
        let id = "push-ups"
        let ink = ChronoColor(light: "#1B2416", dark: "#F1F6EC")
        let secondary = ChronoColor(light: "#64705B", dark: "#A3B098")
        let accent = ChronoColor(light: "#3F7D20", dark: "#8FD14F")
        let onAccent = ChronoColor(light: "#FFFFFF", dark: "#16240B")
        let quiet = ChronoColor(light: "#DCE6D3", dark: "#2F3B27")
        let openURL = "\(urlScheme)://open?widgetId=\(id)"

        func addButton(x: Double, y: Double, width: Double, height: Double) -> ChronoNode {
            .linkButton(.init(
                x: x, y: y, width: width, height: height, cornerRadius: 16,
                label: "10", icon: .plus, fontSize: 17, background: accent, foreground: onAccent,
                url: ChronoVariableAction(documentID: id, key: "count", delta: 10).urlString(scheme: urlScheme),
                pressScale: 0.94, appIntent: appIntent
            ))
        }

        return ChronoSample(
            technique: "Pressed state",
            summary: "The archive stores a normal and a pressed version of each button, and the system switches between them on touch. An App Intent lets the count change without opening the app.",
            document: ChronoDocument(
                id: id,
                title: "Push-Ups",
                subtitle: "Daily push-up count",
                defaultURL: openURL,
                background: ChronoGradient(colors: [
                    ChronoColor(light: "#F5F8F1", dark: "#1C2417"),
                    ChronoColor(light: "#E9F0E2", dark: "#141B10"),
                ], endX: 0),
                variables: ["count": 40]
            ) {
                ChronoTimelineEntry(
                    medium: {
                        ChronoNode.text(.init(
                            text: "{{count}}", x: 18, y: 26, fontSize: 60, weight: .bold, design: .rounded,
                            color: ink, maxWidth: 140
                        ))
                        ChronoNode.text(.init(
                            text: "of 100 push-ups", x: 19, y: 102, fontSize: 13, color: secondary, maxWidth: 140
                        ))
                        addButton(x: 176, y: 14, width: 148, height: 74)
                        ChronoNode.linkButton(.init(
                            x: 176, y: 98, width: 148, height: 46, cornerRadius: 16,
                            label: "History", fontSize: 14, background: quiet, foreground: ink,
                            url: "\(openURL)&page=history", pressScale: 0.94
                        ))
                    },
                    small: {
                        ChronoNode.text(.init(
                            text: "{{count}}", x: 14, y: 10, fontSize: 44, weight: .bold, design: .rounded,
                            color: ink, maxWidth: 130
                        ))
                        ChronoNode.text(.init(
                            text: "of 100 push-ups", x: 15, y: 64, fontSize: 12, color: secondary, maxWidth: 130
                        ))
                        addButton(x: 14, y: 92, width: 130, height: 52)
                    }
                )
            }
        )
    }
}

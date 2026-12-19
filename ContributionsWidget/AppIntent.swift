import WidgetKit
import AppIntents

/// Widget settings: right-click → "Edit widget" → GitHub username
struct ConfigurationAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "GitHub contributions" }
    static var description: IntentDescription { "Display the graph showing a GitHub user’s contributions." }

    @Parameter(title: "Username GitHub", default: "")
    var username: String
}


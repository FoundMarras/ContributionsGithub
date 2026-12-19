import WidgetKit
import SwiftUI

// MARK: - Data model

struct ContributionDay: Decodable, Hashable {
    let date: String   // "yyyy-MM-dd"
    let count: Int
    let level: Int     // 0...4

    private var parts: [Int] { date.split(separator: "-").compactMap { Int($0) } }
    var month: Int { parts.count == 3 ? parts[1] : 1 }
    var dayOfMonth: Int { parts.count == 3 ? parts[2] : 1 }

    var parsedDate: Date? {
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

struct ContributionsResponse: Decodable {
    let total: [String: Int]
    let contributions: [ContributionDay]
}

// MARK: - Data upload (public API, no token)

enum ContributionsAPI {
    static func fetch(username: String) async throws -> ContributionsResponse {
        guard let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github-contributions-api.jogruber.de/v4/\(encoded)?y=last")
        else { throw URLError(.badURL) }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(ContributionsResponse.self, from: data)
    }
}

// MARK: - timeline

struct ContributionsEntry: TimelineEntry {
    let date: Date
    let username: String
    let days: [ContributionDay]
    let total: Int
    let errorMessage: String?

    /// Fake data for previews and widget galleries
    static var sample: ContributionsEntry {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var days: [ContributionDay] = []
        for i in stride(from: 364, through: 0, by: -1) {
            let d = cal.date(byAdding: .day, value: -i, to: today) ?? today
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let level = (i * 7 + i / 3) % 5
            let date = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
            days.append(ContributionDay(date: date, count: level * 2, level: level))
        }
        return ContributionsEntry(date: .now, username: "octocat", days: days,
                                  total: days.reduce(0) { $0 + $1.count }, errorMessage: nil)
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ContributionsEntry { .sample }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> ContributionsEntry {
        if context.isPreview { return .sample }
        return await loadEntry(for: configuration)
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<ContributionsEntry> {
        let entry = await loadEntry(for: configuration)
        // Try again first if there was an error, otherwise every hour
        let minutes = entry.errorMessage == nil ? 60 : 15
        let next = Calendar.current.date(byAdding: .minute, value: minutes, to: .now) ?? .now
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func loadEntry(for configuration: ConfigurationAppIntent) async -> ContributionsEntry {
        let user = configuration.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else {
            return ContributionsEntry(date: .now, username: "", days: [], total: 0, errorMessage: nil)
        }
        do {
            let data = try await ContributionsAPI.fetch(username: user)
            let total = data.total.values.reduce(0, +)
            return ContributionsEntry(date: .now, username: user, days: data.contributions,
                                      total: total, errorMessage: nil)
        } catch {
            return ContributionsEntry(date: .now, username: user, days: [], total: 0,
                                      errorMessage: "Unable to load data from @\(user).\nPlease check your username or your connection.")
        }
    }
}

// MARK: - Calculations on the grid

enum ContributionMath {
    static let months = ["Jan", "Feb", "Mar", "apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static let dayLabels = ["M", "", "W", "", "F", "", ""]

    /// Columns = weeks (Monday to Sunday)
    static func buildWeeks(_ days: [ContributionDay]) -> [[ContributionDay?]] {
        let sorted = days.sorted { $0.date < $1.date }
        guard let firstDate = sorted.first?.parsedDate else { return [] }
        let offset = (Calendar.current.component(.weekday, from: firstDate) + 5) % 7

        var weeks: [[ContributionDay?]] = []
        var week: [ContributionDay?] = Array(repeating: nil, count: offset)
        for day in sorted {
            week.append(day)
            if week.count == 7 {
                weeks.append(week)
                week = []
            }
        }
        if !week.isEmpty {
            weeks.append(week + Array(repeating: nil, count: 7 - week.count))
        }
        return weeks
    }

    /// ‘Month’ label above the column where the month begins (at least 3 columns away)
    static func monthLabels(_ weeks: [[ContributionDay?]]) -> [String?] {
        var result: [String?] = Array(repeating: nil, count: weeks.count)
        var last = -10
        for (i, week) in weeks.enumerated() {
            let present = week.compactMap { $0 }
            let ref = present.first { $0.dayOfMonth == 1 } ?? (i == 0 ? present.first : nil)
            if let ref, i - last >= 3 {
                result[i] = months[ref.month - 1]
                last = i
            }
        }
        return result
    }

    static func currentStreak(_ days: [ContributionDay]) -> Int {
        var sorted = days.sorted { $0.date > $1.date }
        if let first = sorted.first, first.count == 0 { sorted.removeFirst() } // today’s figure may still be 0
        var streak = 0
        for day in sorted {
            if day.count > 0 { streak += 1 } else { break }
        }
        return streak
    }
}

// MARK: - Colours (GitHub dark theme)

extension Color {
    static let widgetBackground = Color(red: 0.086, green: 0.106, blue: 0.133)
    static let contributionLevels: [Color] = [
        Color(red: 0.176, green: 0.200, blue: 0.231),  // 0
        Color(red: 0.055, green: 0.267, blue: 0.161),  // 1
        Color(red: 0.000, green: 0.427, blue: 0.196),  // 2
        Color(red: 0.149, green: 0.651, blue: 0.255),  // 3
        Color(red: 0.224, green: 0.827, blue: 0.325),  // 4
    ]

    static func level(_ level: Int) -> Color {
        contributionLevels[min(max(level, 0), contributionLevels.count - 1)]
    }
}

// MARK: - Viewes

struct ContributionGrid: View {
    let days: [ContributionDay]
    let weeksToShow: Int

    private let labelWidth: CGFloat = 12
    private let monthHeight: CGFloat = 12

    var body: some View {
        let weeks = Array(ContributionMath.buildWeeks(days).suffix(weeksToShow))
        let labels = ContributionMath.monthLabels(weeks)

        GeometryReader { geo in
            let colW = (geo.size.width - labelWidth) / CGFloat(max(weeks.count, 1))
            let rowH = (geo.size.height - monthHeight) / 7
            let step = max(min(colW, rowH), 1)
            let cell = step * 0.8
            let gap = step - cell

            VStack(alignment: .leading, spacing: 0) {
                // mesi
                HStack(spacing: 0) {
                    Color.clear.frame(width: labelWidth, height: monthHeight)
                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        Text(label ?? "")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .frame(width: step, height: monthHeight, alignment: .topLeading)
                    }
                }

                HStack(alignment: .top, spacing: 0) {
                    // days
                    VStack(alignment: .leading, spacing: gap) {
                        ForEach(0..<7, id: \.self) { row in
                            Text(ContributionMath.dayLabels[row])
                                .font(.system(size: 8))
                                .foregroundStyle(.secondary)
                                .frame(width: labelWidth, height: cell, alignment: .leading)
                        }
                    }

                    // squares
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: gap) {
                            ForEach(0..<7, id: \.self) { row in
                                RoundedRectangle(cornerRadius: cell * 0.2)
                                    .fill(week[row].map { Color.level($0.level) } ?? .clear)
                                    .frame(width: cell, height: cell)
                            }
                        }
                        .frame(width: step, alignment: .leading)
                    }
                }
            }
        }
    }
}

struct LegendView: View {
    var body: some View {
        HStack(spacing: 3) {
            Text("Less").padding(.trailing, 2)
            ForEach(0..<5, id: \.self) { l in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.level(l))
                    .frame(width: 10, height: 10)
            }
            Text("More").padding(.leading, 2)
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
    }
}

struct StatView: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 18, weight: .semibold))
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MessageView: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 24))
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ContributionsWidgetEntryView: View {
    var entry: ContributionsEntry
    @Environment(\.widgetFamily) private var family

    private var isLarge: Bool { family == .systemExtraLarge }
    private var weeksToShow: Int { isLarge ? 53 : 20 }
    /// Approximate proportions of the grid, to ensure there are no gaps
    private var gridRatio: CGFloat { isLarge ? 6.6 : 2.6 }

    var body: some View {
        if entry.username.isEmpty {
            MessageView(icon: "person.crop.circle.badge.questionmark",
                        text: "Right-click → Edit widget\nto enter your GitHub username")
        } else if let error = entry.errorMessage {
            MessageView(icon: "exclamationmark.triangle", text: error)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(entry.total) contributions")
                        .font(.system(size: 12, weight: .semibold))
                    Text("over the past year")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("@\(entry.username)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                ContributionGrid(days: entry.days, weeksToShow: weeksToShow)
                    .aspectRatio(gridRatio, contentMode: .fit)

                if isLarge {
                    HStack {
                        Spacer()
                        LegendView()
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 16) {
                        StatView(value: "\(entry.total)", label: "contributions")
                        StatView(value: "\(ContributionMath.currentStreak(entry.days))", label: "consecutive days")
                        StatView(value: "\(entry.days.filter { $0.count > 0 }.count)", label: "active days")
                        StatView(value: "\(entry.days.map(\.count).max() ?? 0)", label: "one-day record")
                    }
                }
            }
        }
    }
}

// MARK: - Widget

struct ContributionsWidget: Widget {
    let kind = "ContributionsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ConfigurationAppIntent.self, provider: Provider()) { entry in
            ContributionsWidgetEntryView(entry: entry)
                .environment(\.colorScheme, .dark)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("GitHub contributions")
        .description("A graph showing your GitHub contributions, by day and month.")
        .supportedFamilies([.systemMedium, .systemExtraLarge])
    }
}

#Preview(as: .systemMedium) {
    ContributionsWidget()
} timeline: {
    ContributionsEntry.sample
}

#Preview(as: .systemExtraLarge) {
    ContributionsWidget()
} timeline: {
    ContributionsEntry.sample
}


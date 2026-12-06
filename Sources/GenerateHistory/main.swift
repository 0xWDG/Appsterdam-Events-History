import EventData
import Foundation

/// Keeps the event count and attendee sum needed for an average.
private struct Totals {
    /// Number of matching events in the selected scope.
    var count = 0
    /// Sum used to calculate the rounded average attendance.
    var attendees = 0
}

/// Repository links are embedded in generated history and statistics pages.
private let repositoryURL = "https://github.com/0xWDG/Appsterdam-Events-History"

/// Maps common variations in event titles to shared statistic labels.
private let nameRules: [(String, String)] = [
    (#"(family\s)?weekend(\sfun:?)?"#, "Weekend Fun"),
    (#"WWL|Weekly Wednesday Lunchtime Lecture|Wednesday Lunchtime"#, "Weekly Wednesday Lunchtime Lectures"),
    (#"uncommon ground"#, "uncommon ground - a space for creators, coders, and makers"),
    (#"(?:Weekly )?Meeten en (?:Day )?Drinken"#, "Weekly Meeten en Drinken"),
    (#"Guru Session"#, "Guru Session"), (#"Pitch Club"#, "Pitch Club"),
    (#"Bike Bri(d)?gade"#, "Appsterdam Bike Brigade"), (#"Lunch Event"#, "Appsterdam Lunch Event"),
    (#"Business Chat"#, "Appsterdam Business Chat"), (#"ndsm"#, "NDSM-Werf Hangout"),
    (#"#PICNIC12"#, "#PICNIC12 Events"), (#"KPN API"#, "KPN API Events"),
    (#"Formal Friday"#, "Formal Friday")
]

/// Generates the event archive, yearly statistics, and per-event Markdown files.
@main
struct GenerateHistory {
    /// Downloads the feed and writes the generated repository files.
    static func main() async throws {
        // Keep the API's ordering so generated tables follow the source feed.
        let groups = try await EventFeed.fetch()
        var archive = ""
        var navigation: [String] = []
        var totals: [String: [String: Totals]] = [:]
        var order: [String: [String]] = [:]

        for group in groups {
            // Upcoming events are stored under the current year for the archive paths.
            let year = group.name == "Upcoming" ? EventFeed.currentYear : group.name
            if !FileManager.default.fileExists(atPath: group.name) {
                try FileManager.default.createDirectory(atPath: group.name, withIntermediateDirectories: true)
            }
            archive += "\n\n## \(group.name)\n"
            archive += "<table><tr><th>Event</th><th>Date</th><th>Location</th><th>Attendees</th></tr>"
            navigation.append(navigationLink(for: group.name))

            for event in group.events {
                // Use the compact API timestamp to choose the month folder and page name.
                let dateParts = event.dateParts
                let month = component(dateParts.start, offset: 4, length: 2)
                let day = component(dateParts.start, offset: 6, length: 2)
                let monthDirectory = "\(year)/\(month)"
                try FileManager.default.createDirectory(atPath: monthDirectory, withIntermediateDirectories: true)
                let filename = eventFilename(event.name, day: day)
                let startDate = EventFeed.isoDate(dateParts.start)
                let endDate = EventFeed.isoDate(dateParts.end)
                let markdown = eventMarkdown(event, startDate: startDate, endDate: endDate)
                try Data(markdown.utf8).write(to: URL(fileURLWithPath: "\(monthDirectory)/\(filename)"))

                // Keep overall and year-specific totals, preserving first-seen event order.
                let canonical = Self.canonicalName(event.name)
                for key in ["overall", year] {
                    if totals[key]?[canonical] == nil { order[key, default: []].append(canonical) }
                    totals[key, default: [:]][canonical, default: Totals()].count += 1
                    totals[key, default: [:]][canonical, default: Totals()].attendees += event.attendees
                }
                archive += archiveRow(event, filename: filename, directory: monthDirectory, date: startDate)
            }
            archive += "</table>"
        }
        let header = "# Appsterdam Events History\n\n"
            + "<a href='\(repositoryURL)/blob/main/README.md'>See event statistics here</a>\n\n"
            + "### Navigation\n\n\(navigation.joined(separator: " | "))"
        archive = header + archive + "\n\n\nGenerated on \(EventFeed.generatedAt)\n\n"
        // Replace the generated index files after all event pages and totals are ready.
        try Data(archive.utf8).write(to: URL(fileURLWithPath: "HISTORY.md"))
        try writeStatistics(totals: totals, order: order)
        try? FileManager.default.removeItem(atPath: "Upcoming")
    }

    /// Builds a readable link for a year group in the archive navigation.
    private static func navigationLink(for year: String) -> String {
        let label = year.prefix(1).uppercased() + year.dropFirst()
        return "<a href='#\(year.lowercased())'>\(label)</a>"
    }

    /// Extracts a fixed-width component from a compact API date.
    private static func component(_ value: String, offset: Int, length: Int) -> String {
        guard value.count >= offset + length else { return "00" }
        let start = value.index(value.startIndex, offsetBy: offset)
        let end = value.index(start, offsetBy: length)
        return String(value[start..<end])
    }

    /// Produces a filesystem-safe event Markdown filename.
    private static func eventFilename(_ name: String, day: String) -> String {
        var safeName = name.replacingOccurrences(
            of: "[^A-Za-z0-9_\\- ]",
            with: "_",
            options: .regularExpression
        )
        if safeName.isEmpty { safeName = "Event" }
        return "\(day) \(safeName).md"
    }

    /// Renders the event's source fields as the historical Markdown page.
    private static func eventMarkdown(_ event: Event, startDate: String, endDate: String) -> String {
        """
        # \(event.name)
        Held at \(startDate) at \(event.locationName) with \(event.attendees) Appsterdammers.

        |Key|Value
        |---|---|
        |id|[\(event.id)](https://www.meetup.com/appsterdam/events/\(event.id)/)|
        |name|\(event.name)|
        |organizer|\(event.organizer)|
        |attendees|\(event.attendees)|
        |begin date|\(startDate)|
        |end date|\(endDate)|
        |price|\(event.price)|
        |location name|\(event.locationName)|
        |location address|\(event.locationAddress)|
        |latitude|\(event.latitude)|
        |longitude|\(event.longitude)|
        |(in-app) icon|\(event.icon)|

        ---

        \(event.description)
        """
    }

    /// Builds the linked table row for an event in the generated archive.
    private static func archiveRow(_ event: Event, filename: String, directory: String, date: String) -> String {
        let place = event.locationName.replacingOccurrences(of: "|", with: "\\|")
        let location: String
        if place.localizedCaseInsensitiveContains("http") {
            location = "<a href='\(place)'>Online</a>"
        } else {
            let address = event.locationAddress
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? event.locationAddress
            location = "<a href='https://maps.apple.com/?q=\(address)'>\(place)</a>"
        }
        let link = "\(repositoryURL)/blob/main/\(directory)/\(filename)"
        return "<tr><td><a href='\(link)'>\(event.name)</a></td>"
            + "<td>\(date)</td><td>\(location)</td><td>\(event.attendees)</td></tr>"
    }

    /// Applies matching rules so recurring event variations share a statistic row.
    private static func canonicalName(_ name: String) -> String {
        var result = name
        for (pattern, replacement) in nameRules where name.range(
            of: pattern,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            result = replacement
        }
        return result
    }

    /// Renders the README statistics tables from event counts and attendee sums.
    /// - Parameters:
    ///   - totals: Counts and attendee sums indexed by year and normalized event name.
    ///   - order: First-seen event names for each year, used to keep output stable.
    private static func writeStatistics(totals: [String: [String: Totals]], order: [String: [String]]) throws {
        var output = "# Appsterdam Events Statistics\n\n"
        output += "<a href='https://0xwdg.github.io/Appsterdam-Events-History/calendar.ics'>"
        output += "Download event calendar</a>\n\n"
        output += "<a href='webcal://0xwdg.github.io/Appsterdam-Events-History/calendar.ics'>"
        output += "Subscribe to event calendar</a>\n\n"
        output += "<a href='\(repositoryURL)/blob/main/HISTORY.md'>See historic events here</a>"
        output += "\n\n### Navigation\n\n"
        let years = order.keys.sorted { $0 == "overall" || ($1 != "overall" && $0 > $1) }
        output += years.map(statisticsNavigationLink).joined(separator: " | ")
        for year in years {
            output += "\n\n## \(year.capitalized) Statistics\n\n"
            output += "<table><tr><th>Event</th><th>Count</th><th>Average Attendees</th></tr>"
            for name in order[year, default: []] {
                guard let value = totals[year]?[name] else { continue }
                // Match the source generator's filter for one-off, low-attendance events.
                let average = Int((Double(value.attendees) / Double(value.count)).rounded())
                if value.count > 1 || average > 2 {
                    output += "<tr><td>\(name)</td><td>\(value.count)</td><td>\(average)</td></tr>"
                }
            }
            output += "</table>"
        }
        output += "\n\n\nGenerated on \(EventFeed.generatedAt)\n\n"
        try Data(output.utf8).write(to: URL(fileURLWithPath: "README.md"))
    }

    /// Creates a navigation anchor for a statistics section.
    private static func statisticsNavigationLink(for year: String) -> String {
        "<a href='#\(year.lowercased())-statistics'>\(year.capitalized)</a>"
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A year group returned by the Appsterdam events API.
public struct EventYear: Decodable {
    /// API display name, such as a calendar year or ``Upcoming``.
    public let name: String
    /// Events listed in this year group.
    public let events: [Event]
}

/// An event record returned by the Appsterdam events API.
public struct Event: Decodable {
    /// Meetup event identifier.
    public let id: String
    /// Comma-separated event organizers.
    public let organizer: String
    /// Start and end timestamps encoded as `YYYYMMDDHHMMSS:YYYYMMDDHHMMSS`.
    public let date: String
    /// Event title.
    public let name: String
    /// User-facing event description.
    public let description: String
    /// Ticket price as provided by the API.
    public let price: String
    /// Display name of the venue.
    public let locationName: String
    /// Venue address.
    public let locationAddress: String
    /// Icon identifier used by the source application.
    public let icon: String
    /// Number of attendees reported by the API.
    public let attendees: String
    /// Venue latitude as provided by the API.
    public let latitude: String
    /// Venue longitude as provided by the API.
    public let longitude: String

    enum CodingKeys: String, CodingKey {
        case id, organizer, date, name, description, price, icon, attendees, latitude, longitude
        case locationName = "location_name"
        case locationAddress = "location_address"
    }

    /// Decodes attendee totals whether the feed represents them as JSON numbers or strings.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        organizer = try container.decode(String.self, forKey: .organizer)
        date = try container.decode(String.self, forKey: .date)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decode(String.self, forKey: .description)
        price = try container.decode(String.self, forKey: .price)
        locationName = try container.decode(String.self, forKey: .locationName)
        locationAddress = try container.decode(String.self, forKey: .locationAddress)
        icon = try container.decode(String.self, forKey: .icon)
        latitude = try container.decode(String.self, forKey: .latitude)
        longitude = try container.decode(String.self, forKey: .longitude)
        if let number = try? container.decode(Int.self, forKey: .attendees) {
            attendees = number
        } else {
            attendees = Int(try container.decode(String.self, forKey: .attendees)) ?? 0
        }
    }

    /// Returns the start and end date components used by the generators.
    public var dateParts: (start: String, end: String) {
        // Keep the full compact timestamp for the calendar tool's time fields.
        let parts = date.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts[1] : parts.first ?? "")
    }
}

/// Loads the shared event feed and provides common formatting helpers.
public enum EventFeed {
    /// The public JSON feed maintained by Appsterdam.
    public static let url = URL(string: "https://raw.githubusercontent.com/Appsterdam/api/main/events.json")!

    /// Downloads and decodes all event year groups.
    /// - Returns: The year groups in API order.
    public static func fetch() async throws -> [EventYear] {
        // URLSession supports HTTPS downloads on both Darwin and Linux Foundation.
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode([EventYear].self, from: data)
    }

    /// Formats a compact API timestamp as an ISO date.
    /// - Parameter timestamp: A timestamp beginning with `YYYYMMDD`.
    /// - Returns: An ISO date, or the original value if it is too short.
    public static func isoDate(_ timestamp: String) -> String {
        guard timestamp.count >= 8 else { return timestamp }
        let value = Array(timestamp)
        return "\(String(value[0..<4]))-\(String(value[4..<6]))-\(String(value[6..<8]))"
    }

    /// Current calendar year in the repository's Amsterdam timezone.
    public static var currentYear: String {
        // Convert the upstream year label "Upcoming" using Amsterdam local time.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return String(calendar.component(.year, from: Date()))
    }

    /// Formats a generation timestamp using the original scripts' timezone.
    public static var generatedAt: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss z"
        return formatter.string(from: Date())
    }
}

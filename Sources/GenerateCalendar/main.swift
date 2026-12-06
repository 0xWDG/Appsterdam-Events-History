import EventData
import Foundation

/// Generates the published iCalendar feed from the Appsterdam event API.
@main
struct GenerateCalendar {
    /// Downloads event data and writes `calendar.ics` in the current directory.
    static func main() async throws {
        // Start with calendar-wide metadata shared by all exported events.
        var calendar = """
        BEGIN:VCALENDAR
        VERSION:2.0
        PRODID:-//wesleydegroot/projects//Appsterdam Event Calendar//EN
        URL:https://0xwdg.github.io/Appsterdam-Events-History/calendar.ics
        NAME:Appsterdam Event Calendar
        X-WR-CALNAME:Appsterdam Event Calendar
        DESCRIPTION:Appsterdam Event Calendar
        X-WR-CALDESC:Appsterdam Event Calendar
        CALSCALE:GREGORIAN
        METHOD:PUBLISH
        TIMEZONE-ID:Europe/Amsterdam
        X-WR-TIMEZONE:Europe/Amsterdam
        REFRESH-INTERVAL;VALUE=DURATION:PT24H
        X-PUBLISHED-TTL:PT24H\r\n
        """
        // Each API event becomes one VEVENT component in the published feed.
        for year in try await EventFeed.fetch() {
            for event in year.events {
                calendar += eventComponent(event)
            }
        }
        calendar += "END:VCALENDAR"
        // Write the complete feed only after every event has been formatted.
        try Data(calendar.utf8).write(to: URL(fileURLWithPath: "calendar.ics"))
    }

    /// Converts one event into its iCalendar component.
    private static func eventComponent(_ event: Event) -> String {
        let parts = event.dateParts
        guard parts.start.count >= 8 else { return "" }
        let startTime = parts.start.count >= 14 ? String(parts.start.suffix(6)) : "000000"
        let endTime = parts.end.count >= 14 ? String(parts.end.suffix(6)) : "000000"
        #if os(macOS)
        let name = event.name + " (Local)"
        #else
        let name = event.name
        #endif
        let source = name + String(parts.start.prefix(8)) + startTime + endTime
        // Keep identifiers stable for unchanged event fields, as in the PHP version.
        let uid = MD5.digest(Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        var component = "BEGIN:VEVENT\nUID:\(uid)@events.appsterdam.rs\n"
        component += "SUMMARY:\(escape(name))\nDESCRIPTION:\(escape(event.description))\n"
        if startTime == "000000" {
            component += "DTSTART;VALUE=DATE:\(String(parts.start.prefix(8)))\n"
        } else {
            component += "DTSTART:\(String(parts.start.prefix(8)))T\(startTime)\n"
            component += "DTEND:\(String(parts.end.prefix(8)))T\(endTime)\n"
        }
        let location = event.locationAddress.isEmpty ? "Online" : event.locationAddress
        component += "LOCATION:\(escape(location))\nCLASS:PUBLIC\nSTATUS:CONFIRMED\n"
        component += organizerLines(event.organizer)
        component += attendeeLines(event.attendees)
        component += "CATEGORIES:Appsterdam Events\n"
        component += "URL:https://meetup.com/appsterdam/events/\(event.id)\nEND:VEVENT\n"
        return component
    }

    /// Creates organizer and organizer-attendee properties for an event.
    private static func organizerLines(_ organizerList: String) -> String {
        var lines = ""
        for (index, organizer) in organizerList.components(separatedBy: ", ").enumerated() {
            let firstName = organizer.split(separator: " ").first.map(String.init) ?? ""
            let escaped = escape(organizer)
            if index == 0 {
                lines += "ORGANIZER;CN=\"\(escaped)\":MAILTO:\(firstName)@appsterdam.rs\n"
            }
            lines += "ATTENDEE;PARTSTAT=ACCEPTED;RSVP=TRUE;CN=\"\(escaped)\":"
            lines += "MAILTO:\(firstName)@appsterdam.rs\n"
        }
        return lines
    }

    /// Adds synthetic attendee entries matching the source generator's output.
    private static func attendeeLines(_ count: Int) -> String {
        guard count > 2 else { return "" }
        // The API attendee count includes the two organizers represented above.
        return (0..<(count - 2)).map { index in
            "ATTENDEE;PARTSTAT=ACCEPTED;RSVP=TRUE;CN=\"Attendee \(index)\":"
                + "MAILTO:\(index)@attendee.appsterdam.rs\n"
        }.joined()
    }

    /// Escapes text according to iCalendar text value rules.
    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }
}

/// Computes MD5 digests without relying on a platform-specific crypto module.
private enum MD5 {
    private static let shifts: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
    ]

    /// Returns the standard 16-byte MD5 hash for the supplied message.
    /// - Parameter data: Bytes to hash.
    /// - Returns: The digest in the byte order used by conventional MD5 hex strings.
    static func digest(_ data: Data) -> [UInt8] {
        var message = Array(data)
        let bitLength = UInt64(message.count) &* 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        withUnsafeBytes(of: bitLength.littleEndian) { message.append(contentsOf: $0) }

        var state: [UInt32] = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
        let constants = (0..<64).map { index in
            UInt32(abs(sin(Double(index + 1))) * 4_294_967_296)
        }

        for offset in stride(from: 0, to: message.count, by: 64) {
            let block = Array(message[offset..<(offset + 64)])
            process(block: block, state: &state, constants: constants)
        }

        return state.flatMap { value in
            [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8),
             UInt8(truncatingIfNeeded: value >> 16), UInt8(truncatingIfNeeded: value >> 24)]
        }
    }

    /// Reads the 512-bit block as sixteen little-endian 32-bit words.
    private static func messageWords(from chunk: [UInt8]) -> [UInt32] {
        var words: [UInt32] = []
        for index in stride(from: 0, to: 64, by: 4) {
            let byte0 = UInt32(chunk[index])
            let byte1 = UInt32(chunk[index + 1]) << 8
            let byte2 = UInt32(chunk[index + 2]) << 16
            let byte3 = UInt32(chunk[index + 3]) << 24
            words.append(byte0 | byte1 | byte2 | byte3)
        }
        return words
    }

    /// Applies all 64 MD5 rounds to one block and folds the result into the digest state.
    private static func process(block: [UInt8], state: inout [UInt32], constants: [UInt32]) {
        let words = messageWords(from: block)
        var firstState = state[0]
        var secondState = state[1]
        var thirdState = state[2]
        var fourthState = state[3]

        for index in 0..<64 {
            let function: UInt32
            let wordIndex: Int
            switch index {
            case 0..<16:
                function = (secondState & thirdState) | (~secondState & fourthState)
                wordIndex = index
            case 16..<32:
                function = (fourthState & secondState) | (~fourthState & thirdState)
                wordIndex = (5 * index + 1) % 16
            case 32..<48:
                function = secondState ^ thirdState ^ fourthState
                wordIndex = (3 * index + 5) % 16
            default:
                function = thirdState ^ (secondState | ~fourthState)
                wordIndex = (7 * index) % 16
            }
            let sum = firstState &+ function &+ constants[index] &+ words[wordIndex]
            let rotated = (sum << shifts[index]) | (sum >> (32 - shifts[index]))
            (firstState, secondState, thirdState, fourthState) = (
                fourthState,
                secondState &+ rotated,
                secondState,
                thirdState
            )
        }
        state[0] &+= firstState
        state[1] &+= secondState
        state[2] &+= thirdState
        state[3] &+= fourthState
    }
}

import Foundation

enum French {
    static let locale = Locale(identifier: "fr_FR")
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar
    }

    static func cleanLine(_ value: String, max: Int) -> String {
        let collapsed = value.split { $0.isWhitespace }.joined(separator: " ")
        return String(collapsed.prefix(max))
    }

    static func cleanText(_ value: String, max: Int) -> String {
        let normalized = value.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(normalized.prefix(max))
    }

    static func initial(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased(with: locale)
    }

    static func isoDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 1800
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func date(fromISODay value: String) -> Date? {
        let piece = String(value.prefix(10))
        let numbers = piece.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        var parts = DateComponents()
        parts.year = numbers[0]
        parts.month = numbers[1]
        parts.day = numbers[2]
        return calendar.date(from: parts)
    }

    static func todayISO() -> String {
        isoDay(Date())
    }

    static var earliestDay: Date {
        date(fromISODay: "1800-01-01") ?? Date(timeIntervalSince1970: 0)
    }

    static func formatDay(_ value: String?) -> String {
        guard let value, let date = date(fromISODay: value) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: date)
    }

    static func formatStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate("d MMM HH:mm")
        return formatter.string(from: date)
    }

    static func counts(relation: String, memories: Int, notes: Int) -> String {
        let memoryLabel = memories == 1 ? "1 souvenir" : "\(memories) souvenirs"
        let noteLabel = notes == 1 ? "1 hommage" : "\(notes) hommages"
        return "\(relation) · \(memoryLabel) · \(noteLabel)"
    }

    static func lifeDates(birth: String?, death: String?) -> String {
        var parts: [String] = []
        if let birth, !formatDay(birth).isEmpty { parts.append("Naissance : \(formatDay(birth))") }
        if let death, !formatDay(death).isEmpty { parts.append("Décès : \(formatDay(death))") }
        return parts.joined(separator: " · ")
    }
}

enum APIDate {
    static func parse(_ value: String?) -> Date? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }
        guard let regex = try? NSRegularExpression(pattern: #"\.(\d+)(Z|[+-]\d{2}:?\d{2})$"#) else { return nil }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        guard let match = regex.firstMatch(in: raw, range: range),
              let fracRange = Range(match.range(at: 1), in: raw),
              let zoneRange = Range(match.range(at: 2), in: raw),
              let headRange = Range(NSRange(location: 0, length: match.range.location), in: raw) else {
            return nil
        }
        let fraction = String(raw[fracRange].prefix(3))
        let padded = fraction.padding(toLength: 3, withPad: "0", startingAt: 0)
        let rebuilt = "\(raw[headRange]).\(padded)\(raw[zoneRange])"
        return fractional.date(from: rebuilt)
    }

    static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

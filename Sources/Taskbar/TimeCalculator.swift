import Foundation
import SwiftUI

/// Adds, subtracts and compares times, typed the way you'd say them:
///   9:30 am to 5:15 pm      → 7 h 45 min (also 7:45 and 7.75 hours)
///   1:45 + 2:30 − 0:20      → 3 h 55 min
///   now + 90 min            → the time then
///   9am + 7.5h              → 4:30 pm
///   1:15 × 4                → 5 h
/// A time of day has am or pm, is "now", "noon" or "midnight", or sits either
/// side of "to". Anything else with a colon is a length of time (h:mm), and
/// lengths can also be written with units: 1h 30m, 90 min, 45s, 1.5 hours.
enum TimeCalculator {
    enum Value: Equatable {
        /// Seconds since midnight, today. May run past a day after adding.
        case timeOfDay(TimeInterval)
        case duration(TimeInterval)
    }

    struct Result: Equatable {
        let value: Value
        /// The big line: "7:45" or "4:30 pm".
        let main: String
        /// The small line under it.
        let detail: String
    }

    // MARK: Evaluating

    static func evaluate(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> Result? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let nowSeconds = secondsSinceMidnight(now, calendar: calendar)

        // "A to B": how long from one time of day to the next.
        if let range = text.range(of: #"\s+(to|until|till|→|-{1,2}>)\s+"#, options: [.regularExpression, .caseInsensitive]) {
            guard let start = timeOfDay(String(text[..<range.lowerBound]), now: nowSeconds),
                  let end = timeOfDay(String(text[range.upperBound...]), now: nowSeconds) else { return nil }
            var length = end.seconds - start.seconds
            if length < 0 {
                // "9:30 to 5:15" means the afternoon; "22:00 to 6:00" runs past midnight.
                length += end.isExplicit || end.seconds >= 13 * 3600 || length + 43_200 <= 0 ? 86_400 : 43_200
            }
            return result(.duration(length))
        }

        var tokens = tokenize(text)
        guard !tokens.isEmpty else { return nil }
        var value: Value
        guard let first = operand(&tokens, now: nowSeconds) else { return nil }
        value = first
        while let op = tokens.first {
            tokens.removeFirst()
            switch op {
            case "+", "-":
                guard let next = operand(&tokens, now: nowSeconds) else { return nil }
                switch (value, next) {
                case (.timeOfDay(let a), .duration(let b)):
                    value = .timeOfDay(op == "+" ? a + b : a - b)
                case (.duration(let a), .duration(let b)):
                    value = .duration(op == "+" ? a + b : a - b)
                case (.timeOfDay(let a), .timeOfDay(let b)) where op == "-":
                    var length = a - b
                    if length < 0 { length += 86_400 }
                    value = .duration(length)
                case (.duration(let a), .timeOfDay(let b)) where op == "+":
                    value = .timeOfDay(a + b)
                default:
                    return nil
                }
            case "*", "/":
                guard let factorText = tokens.first, let factor = Double(factorText), factor != 0 || op == "*" else { return nil }
                tokens.removeFirst()
                guard case .duration(let length) = value else { return nil }
                value = .duration(op == "*" ? length * factor : length / factor)
            default:
                return nil
            }
        }
        return result(value)
    }

    /// A length of time on its own, as typed into the countdown timer: "10" is
    /// minutes, "7:30" is minutes and seconds, "1:00:00" adds hours, and units
    /// work too ("1h 15m", "90s").
    static func parseTimerLength(_ input: String) -> TimeInterval? {
        let text = input.trimmingCharacters(in: .whitespaces).lowercased()
        if let minutes = Double(text) { return minutes > 0 ? minutes * 60 : nil }
        let parts = text.split(separator: ":").map { Double($0) }
        if parts.count >= 2, parts.count <= 3, parts.allSatisfy({ $0 != nil }) {
            let numbers = parts.compactMap { $0 }
            let seconds = numbers.count == 2
                ? numbers[0] * 60 + numbers[1]
                : numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
            return seconds > 0 ? seconds : nil
        }
        var tokens = tokenize(text)
        guard let length = unitDuration(&tokens), tokens.isEmpty, length > 0 else { return nil }
        return length
    }

    // MARK: Reading the input

    /// Numbers (with colons and dots), words, and + − × ÷.
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        func flush() { if !current.isEmpty { tokens.append(current); current = "" } }
        for character in text.lowercased() {
            switch character {
            case "+": flush(); tokens.append("+")
            case "-", "−", "–": flush(); tokens.append("-")
            case "*", "×":
                flush(); tokens.append("*")
            case "x" where current.isEmpty || current.last?.isNumber == true:
                // "2x3" or "1:15 x 4", but not the x in a word.
                flush(); tokens.append("*")
            case "/", "÷": flush(); tokens.append("/")
            case " ", "\t", ",": flush()
            default:
                // "9:30am" → "9:30", "am"; "90min" → "90", "min".
                if let last = current.last, last.isNumber != character.isNumber, character != ":", character != ".", last != ":", last != "." {
                    flush()
                }
                current.append(character)
            }
        }
        flush()
        return tokens
    }

    /// One time of day or length of time, taken off the front of the tokens.
    private static func operand(_ tokens: inout [String], now: TimeInterval) -> Value? {
        guard let first = tokens.first else { return nil }
        if ["now", "noon", "midnight"].contains(first) {
            tokens.removeFirst()
            return .timeOfDay(first == "now" ? now : first == "noon" ? 43_200 : 0)
        }
        // "9:30 am", "9am", "17:30 pm" isn't a thing but "5:30 pm" is.
        if tokens.count >= 2, ["am", "pm", "a.m.", "p.m."].contains(tokens[1]), let clock = clockTime(first, meridiem: tokens[1]) {
            tokens.removeFirst(2)
            return .timeOfDay(clock)
        }
        if first.contains(":"), let length = colonDuration(first) {
            tokens.removeFirst()
            return .duration(length)
        }
        if let length = unitDuration(&tokens) { return .duration(length) }
        return nil
    }

    /// A time of day for either side of "to": am/pm, "now", or a bare 24-hour
    /// time such as 17:30 or 9. `isExplicit` says it had am/pm or was a word.
    private static func timeOfDay(_ text: String, now: TimeInterval) -> (seconds: TimeInterval, isExplicit: Bool)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // "9" or "17" on its own: an hour.
        if let hour = Double(trimmed) { return hour >= 0 && hour <= 24 ? (hour * 3600, false) : nil }
        var tokens = tokenize(trimmed)
        guard let value = operand(&tokens, now: now), tokens.isEmpty else { return nil }
        switch value {
        case .timeOfDay(let seconds): return (seconds, true)
        case .duration(let seconds): return trimmed.contains(":") && seconds <= 86_400 ? (seconds, false) : nil
        }
    }

    /// "9:30" with "am" or "pm".
    private static func clockTime(_ text: String, meridiem: String) -> TimeInterval? {
        let parts = text.split(separator: ":")
        guard let hour = Double(parts[0]), hour >= 1, hour <= 12 else { return nil }
        let minutes = parts.count > 1 ? Double(parts[1]) : 0
        guard let minutes, minutes >= 0, minutes < 60, parts.count <= 2 else { return nil }
        var hours = hour.truncatingRemainder(dividingBy: 12)
        if meridiem.hasPrefix("p") { hours += 12 }
        return hours * 3600 + minutes * 60
    }

    /// "1:30" (h:mm) or "1:30:15" (h:mm:ss).
    private static func colonDuration(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let numbers = parts.compactMap { $0 }
        guard numbers.dropFirst().allSatisfy({ $0 >= 0 && $0 < 60 }) else { return nil }
        return numbers[0] * 3600 + numbers[1] * 60 + (numbers.count == 3 ? numbers[2] : 0)
    }

    /// "1h 30m", "90 min", "1.5 hours", "45s". A bare number counts as minutes.
    private static func unitDuration(_ tokens: inout [String]) -> TimeInterval? {
        var total: TimeInterval = 0
        var found = false
        while let number = tokens.first.flatMap(Double.init) {
            let unit = tokens.count > 1 ? tokens[1] : ""
            let scale: TimeInterval?
            switch unit {
            case "h", "hr", "hrs", "hour", "hours": scale = 3600
            case "m", "min", "mins", "minute", "minutes": scale = 60
            case "s", "sec", "secs", "second", "seconds": scale = 1
            case "d", "day", "days": scale = 86_400
            default: scale = nil
            }
            if let scale {
                tokens.removeFirst(2)
                total += number * scale
            } else {
                // A bare number: minutes, unless it's the factor after × or ÷.
                tokens.removeFirst()
                total += number * 60
            }
            found = true
        }
        return found ? total : nil
    }

    // MARK: Showing the answer

    private static func result(_ value: Value) -> Result {
        switch value {
        case .duration(let seconds):
            let sign = seconds < 0 ? "−" : ""
            let length = abs(seconds)
            let hours = length / 3600
            let decimal = hours.formatted(.number.precision(.fractionLength(0...2)))
            return Result(
                value: value,
                main: sign + clock(length),
                detail: "\(sign)\(formatDuration(length, showSeconds: true)) · \(sign)\(decimal) hours"
            )
        case .timeOfDay(let seconds):
            let days = Int((seconds / 86_400).rounded(.down))
            let inDay = seconds - TimeInterval(days) * 86_400
            let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(inDay)
            let when: String
            switch days {
            case 0: when = "today"
            case 1: when = "tomorrow"
            case -1: when = "yesterday"
            default: when = days > 0 ? "in \(days) days" : "\(-days) days ago"
            }
            let time = date.formatted(date: .omitted, time: .shortened)
            return Result(value: value, main: time, detail: "\(when.prefix(1).uppercased() + when.dropFirst()), at \(time)")
        }
    }

    /// 7:45, or 1:02:30 when there are seconds.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return secs == 0 ? String(format: "%d:%02d", hours, minutes) : String(format: "%d:%02d:%02d", hours, minutes, secs)
    }

    static func secondsSinceMidnight(_ date: Date, calendar: Calendar) -> TimeInterval {
        date.timeIntervalSince(calendar.startOfDay(for: date))
    }
}

// MARK: - View

@MainActor
final class TimeCalculatorState: ObservableObject {
    @Published var input = ""

    static let examples = ["9:00 am to 5:30 pm", "1:45 + 2:30", "now + 90 min", "7.5h × 5"]
}

struct TimeCalculatorView: View {
    @ObservedObject var state: TimeCalculatorState
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Type times, like 9:30 am to 5 pm", text: $state.input)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(focused ? 0.25 : 0.1)))
                .focused($focused)
                .onAppear { focused = true }

            TimelineView(.everyMinute) { context in
                let result = TimeCalculator.evaluate(state.input, now: context.date)
                VStack(alignment: .leading, spacing: 3) {
                    Text(result?.main ?? (state.input.isEmpty ? " " : "—"))
                        .font(.system(size: 30, weight: .medium))
                        .monospacedDigit()
                        .textSelection(.enabled)
                    Text(result?.detail ?? (state.input.isEmpty ? "The answer shows here." : "Not sure what that means yet."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    if let result {
                        Button("Copy \(result.main)") { copyToPasteboard(result.main) }
                    }
                }
            }

            Text("Try")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(TimeCalculatorState.examples, id: \.self) { example in
                    Chip(title: example) { state.input = example }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }
}

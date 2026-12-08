import AppKit
import SwiftUI
import Carbon.HIToolbox

// MARK: - Model

/// A calculator that works on whole expressions, with history kept between launches.
/// Internally the expression uses + - * / % ( ) and "." for decimals.
@MainActor
final class CalculatorModel: ObservableObject {
    static let shared = CalculatorModel()

    struct Entry: Codable, Identifiable, Hashable {
        var id = UUID()
        let expression: String
        let result: String
    }

    @Published private(set) var expression = ""
    /// After "=", the expression that was worked out (shown above the result).
    @Published private(set) var evaluated: String?
    @Published private(set) var error: String?
    @Published private(set) var history: [Entry] = []

    private static let historyKey = "calculatorHistory"
    private static let historyLimit = 100

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            history = saved
        }
    }

    var isClear: Bool { expression.isEmpty && evaluated == nil && error == nil }

    // MARK: Display

    /// The big line: what you're typing, or the result after "=".
    var mainText: String {
        if let error { return error }
        if expression.isEmpty { return "0" }
        return evaluated == nil ? Self.pretty(expression) : Self.formatForDisplay(expression)
    }

    /// The small line: the worked-out expression after "=", or a live answer while typing.
    var secondaryText: String {
        if let evaluated { return Self.pretty(evaluated) + " =" }
        if error == nil, Self.containsOperator(expression), let value = Self.evaluate(Self.completed(expression)) {
            return "= " + Self.format(value, grouping: true)
        }
        return " "
    }

    // MARK: Input

    func input(_ token: String) {
        error = nil
        // After "=", a number or "(" starts a new calculation; an operator carries on from the result.
        if evaluated != nil, token.first.map({ $0.isNumber || $0 == "." || $0 == "(" }) == true {
            expression = ""
        }
        let last = expression.last

        switch token {
        case "0"..."9":
            if last == ")" || last == "%" { expression += "*" }
            expression += token

        case ".":
            if Self.currentNumber(in: expression).contains(".") { break }
            if let last, last.isNumber { expression += "." } else {
                if last == ")" || last == "%" { expression += "*" }
                expression += "0."
            }

        case "+", "-", "*", "/":
            if expression.isEmpty {
                if token == "-" { expression = "-" }
                break
            }
            if let last, "+-*/".contains(last) {
                // Allow a minus after × or ÷ for negative numbers; otherwise replace.
                if token == "-", "*/".contains(last) { expression += "-"; break }
                expression.removeLast()
                if let previous = expression.last, "*/".contains(previous), last == "-" { expression.removeLast() }
                if expression.isEmpty { break }
            }
            if expression.last == "(" && token != "-" { break }
            if expression.last == "." { expression += "0" }
            expression += token

        case "%":
            if let last, last.isNumber || last == ")" { expression += "%" }

        case "(":
            if let last, last.isNumber || last == ")" || last == "%" { expression += "*" }
            expression += "("

        case ")":
            let open = expression.filter { $0 == "(" }.count
            let closed = expression.filter { $0 == ")" }.count
            if open > closed, let last, last.isNumber || last == ")" || last == "%" { expression += ")" }

        default:
            break
        }
        evaluated = nil
    }

    func backspace() {
        error = nil
        if evaluated != nil {
            evaluated = nil
            return
        }
        if !expression.isEmpty { expression.removeLast() }
    }

    func clear() {
        expression = ""
        evaluated = nil
        error = nil
    }

    /// ± : flips the sign of the number being typed.
    func toggleSign() {
        error = nil
        evaluated = nil
        let number = Self.currentNumber(in: expression)
        let start = expression.index(expression.endIndex, offsetBy: -number.count)
        let before = expression[..<start]
        if before.hasSuffix("-"), before.dropLast().last.map({ "+-*/(".contains($0) }) ?? true {
            expression = String(before.dropLast()) + number
        } else {
            expression = String(before) + "-" + number
        }
    }

    func equals() {
        guard !expression.isEmpty, evaluated == nil else { return }
        let full = Self.completed(expression)
        guard let value = Self.evaluate(full) else {
            error = Self.dividesByZero(full) ? "Can't divide by zero" : "Invalid expression"
            return
        }
        let result = Self.format(value, grouping: false)
        if Self.containsOperator(full) {
            history.append(Entry(expression: full, result: result))
            if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
            saveHistory()
        }
        evaluated = full
        expression = result
    }

    /// Puts a past result back into the calculation.
    func use(_ entry: Entry) {
        error = nil
        if evaluated != nil || expression.isEmpty {
            expression = entry.result
        } else if let last = expression.last, "+-*/(".contains(last) {
            expression += entry.result
        } else {
            expression = entry.result
        }
        evaluated = nil
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    func copyResult() {
        let text = evaluated != nil ? expression : (Self.evaluate(Self.completed(expression)).map { Self.format($0, grouping: false) } ?? expression)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func paste() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        let cleaned = text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: "")
        for character in cleaned where "0123456789.+-*/%()".contains(character) {
            input(String(character))
        }
    }

    private func saveHistory() {
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: Self.historyKey)
    }

    // MARK: Helpers

    static func pretty(_ expression: String) -> String {
        var out = ""
        for character in expression {
            switch character {
            case "*": out += " × "
            case "/": out += " ÷ "
            case "+" where out.last == "e":
                out += "+"    // exponent, as in 1.5e+20
            case "-" where out.last == "e":
                out += "−"
            case "+": out += " + "
            case "-":
                // A minus that starts a number stays attached to it.
                if let last = out.last, last.isNumber || last == ")" || last == "%" { out += " − " } else { out += "−" }
            default: out.append(character)
            }
        }
        return out.replacingOccurrences(of: "  ", with: " ")
    }

    private static func formatForDisplay(_ number: String) -> String {
        guard let value = Double(number) else { return number }
        return format(value, grouping: true)
    }

    static func format(_ value: Double, grouping: Bool) -> String {
        if value.isNaN || value.isInfinite { return "Error" }
        let magnitude = abs(value)
        if magnitude != 0 && (magnitude >= 1e15 || magnitude < 1e-9) {
            return String(format: "%.10g", value)    // e.g. 9.99999998e+17
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = 15
        formatter.usesGroupingSeparator = grouping
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if grouping { formatter.groupingSeparator = ","; formatter.groupingSize = 3 }
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func containsOperator(_ expression: String) -> Bool {
        expression.dropFirst().contains { "+-*/%()".contains($0) }
    }

    private static func currentNumber(in expression: String) -> String {
        String(expression.reversed().prefix { $0.isNumber || $0 == "." }.reversed())
    }

    /// Drops a trailing operator and closes open brackets, so "2×(3+" works out.
    private static func completed(_ expression: String) -> String {
        var result = expression
        while let last = result.last, "+-*/(.".contains(last) { result.removeLast() }
        let open = result.filter { $0 == "(" }.count - result.filter { $0 == ")" }.count
        if open > 0 { result += String(repeating: ")", count: open) }
        return result
    }

    private static func dividesByZero(_ expression: String) -> Bool {
        var parser = Parser(expression)
        _ = parser.parse()
        return parser.dividedByZero
    }

    static func evaluate(_ expression: String) -> Double? {
        guard !expression.isEmpty else { return nil }
        var parser = Parser(expression)
        return parser.parse()
    }

    /// expression := term (("+" | "-") term)*
    /// term       := factor (("*" | "/") factor)*
    /// factor     := ("-" | "+") factor | postfix
    /// postfix    := primary "%"*
    /// primary    := number | "(" expression ")"
    private struct Parser {
        let characters: [Character]
        var index = 0
        var dividedByZero = false

        init(_ text: String) { characters = Array(text) }

        mutating func parse() -> Double? {
            guard let value = parseExpression(), index == characters.count, value.isFinite else { return nil }
            return value
        }

        private var current: Character? { index < characters.count ? characters[index] : nil }

        private mutating func parseExpression() -> Double? {
            guard var value = parseTerm() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                value = op == "+" ? value + rhs : value - rhs
            }
            return value
        }

        private mutating func parseTerm() -> Double? {
            guard var value = parseFactor() else { return nil }
            while let op = current, op == "*" || op == "/" {
                index += 1
                guard let rhs = parseFactor() else { return nil }
                if op == "/" {
                    if rhs == 0 { dividedByZero = true; return nil }
                    value /= rhs
                } else {
                    value *= rhs
                }
            }
            return value
        }

        private mutating func parseFactor() -> Double? {
            if current == "-" { index += 1; return parseFactor().map { -$0 } }
            if current == "+" { index += 1; return parseFactor() }
            guard var value = parsePrimary() else { return nil }
            while current == "%" {
                index += 1
                value /= 100
            }
            return value
        }

        private mutating func parsePrimary() -> Double? {
            if current == "(" {
                index += 1
                let value = parseExpression()
                guard current == ")" else { return nil }
                index += 1
                return value
            }
            let start = index
            while let character = current, character.isNumber || character == "." { index += 1 }
            guard index > start else { return nil }
            // Very large or small results come back as e.g. 1.5E20.
            if current == "E" || current == "e" {
                var end = index + 1
                if end < characters.count, characters[end] == "+" || characters[end] == "-" { end += 1 }
                let digitsStart = end
                while end < characters.count, characters[end].isNumber { end += 1 }
                if end > digitsStart { index = end }
            }
            return Double(String(characters[start..<index]))
        }
    }
}

// MARK: - Keyboard

extension CalculatorModel {
    /// Handles a key press in the calculator flyout. Returns false for keys it doesn't use.
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags == .command {
            switch event.charactersIgnoringModifiers {
            case "c": copyResult(); return true
            case "v": paste(); return true
            default: return false
            }
        }
        guard flags.isEmpty else { return false }

        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: equals(); return true
        case kVK_Delete: backspace(); return true
        case kVK_ForwardDelete, kVK_ANSI_KeypadClear: clear(); return true
        default: break
        }
        guard let characters = event.characters, characters.count == 1, let character = characters.first else { return false }
        switch character {
        case "0"..."9", ".", "+", "-", "*", "/", "%", "(", ")": input(String(character))
        case ",": input(".")
        case "x", "X": input("*")
        case "=": equals()
        case "c", "C": clear()
        default: return false
        }
        return true
    }
}

// MARK: - View

struct CalculatorView: View {
    @ObservedObject var model: CalculatorModel

    var body: some View {
        VStack(spacing: 0) {
            history
            Divider().opacity(0.6)
            display
            keypad
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("History")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.history.isEmpty {
                    FlyoutIconButton(icon: .trash2, help: "Clear history", action: model.clearHistory)
                        .foregroundStyle(.secondary)
                }
                FlyoutPinButton(kind: .calculator)
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.top, 6)
            .padding(.bottom, 2)

            if model.history.isEmpty {
                Text("Calculations you finish with = appear here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .trailing, spacing: 0) {
                            ForEach(model.history) { entry in
                                HistoryRow(entry: entry, model: model).id(entry.id)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)
                    }
                    .onAppear { proxy.scrollTo(model.history.last?.id, anchor: .bottom) }
                    .onChange(of: model.history.count) { _, _ in
                        proxy.scrollTo(model.history.last?.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(height: 130)
    }

    private var display: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(model.secondaryText)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            Text(model.mainText)
                .font(.system(size: model.error == nil ? 30 : 18, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .truncationMode(.head)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var keypad: some View {
        let rows: [[CalcKey]] = [
            [.clear, .backspace, .percent, .op("/")],
            [.digit("7"), .digit("8"), .digit("9"), .op("*")],
            [.digit("4"), .digit("5"), .digit("6"), .op("-")],
            [.digit("1"), .digit("2"), .digit("3"), .op("+")],
            [.sign, .digit("0"), .point, .equals],
        ]
        return VStack(spacing: 4) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(rows[row], id: \.self) { key in
                        CalcButton(key: key, model: model)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}

private struct HistoryRow: View {
    let entry: CalculatorModel.Entry
    @ObservedObject var model: CalculatorModel
    @State private var hover = false

    var body: some View {
        Button { model.use(entry) } label: {
            VStack(alignment: .trailing, spacing: 0) {
                Text(CalculatorModel.pretty(entry.expression) + " =")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Text(CalculatorModel.format(Double(entry.result) ?? 0, grouping: true))
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Use this result")
        .contextMenu {
            Button("Copy Result") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.result, forType: .string)
            }
            Button("Use Result") { model.use(entry) }
        }
    }
}

private enum CalcKey: Hashable {
    case digit(String), op(String), clear, backspace, percent, sign, point, equals

    var label: String {
        switch self {
        case .digit(let d): return d
        case .op("/"): return "÷"
        case .op("*"): return "×"
        case .op("-"): return "−"
        case .op(let o): return o
        case .clear: return "C"
        case .backspace: return "⌫"
        case .percent: return "%"
        case .sign: return "±"
        case .point: return "."
        case .equals: return "="
        }
    }
}

private struct CalcButton: View {
    let key: CalcKey
    @ObservedObject var model: CalculatorModel
    @State private var hover = false

    var body: some View {
        Button(action: press) {
            Text(key.label)
                .font(.system(size: 16, weight: isDigit ? .medium : .regular))
                .foregroundStyle(key == .equals ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(background)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private var isDigit: Bool {
        if case .digit = key { return true }
        return key == .point || key == .sign
    }

    private var background: Color {
        if key == .equals { return Color.accentColor.opacity(hover ? 0.85 : 1) }
        let base = isDigit ? 0.1 : 0.05
        return Color.primary.opacity(hover ? base + 0.06 : base)
    }

    private func press() {
        switch key {
        case .digit(let digit): model.input(digit)
        case .op(let op): model.input(op)
        case .clear: model.clear()
        case .backspace: model.backspace()
        case .percent: model.input("%")
        case .sign: model.toggleSign()
        case .point: model.input(".")
        case .equals: model.equals()
        }
    }
}

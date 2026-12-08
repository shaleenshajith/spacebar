import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - Rules

/// The game itself, without timing or drawing, so it can be tested.
struct SnakeGame {
    struct Point: Hashable { var x: Int; var y: Int }

    enum Direction {
        case up, down, left, right

        var opposite: Direction {
            switch self {
            case .up: return .down
            case .down: return .up
            case .left: return .right
            case .right: return .left
            }
        }

        var step: (dx: Int, dy: Int) {
            switch self {
            case .up: return (0, -1)
            case .down: return (0, 1)
            case .left: return (-1, 0)
            case .right: return (1, 0)
            }
        }
    }

    enum Outcome { case moved, ate, died }

    let columns: Int
    let rows: Int
    /// Head first.
    private(set) var snake: [Point]
    private(set) var direction: Direction = .right
    /// Turns pressed faster than the snake moves, played one per step.
    private var turns: [Direction] = []
    private(set) var food: Point
    private(set) var score = 0
    private(set) var isOver = false

    init(columns: Int = 20, rows: Int = 14, food: Point? = nil) {
        self.columns = columns
        self.rows = rows
        let middle = Point(x: columns / 4 + 2, y: rows / 2)
        snake = [middle, Point(x: middle.x - 1, y: middle.y), Point(x: middle.x - 2, y: middle.y)]
        self.food = food ?? Point(x: columns * 3 / 4, y: rows / 2)
    }

    /// A game already under way, for the tests.
    init(columns: Int, rows: Int, snake: [Point], direction: Direction, food: Point) {
        self.columns = columns
        self.rows = rows
        self.snake = snake
        self.direction = direction
        self.food = food
    }

    /// Ignored if it would turn the snake back on itself.
    mutating func turn(_ new: Direction) {
        let last = turns.last ?? direction
        guard new != last, new != last.opposite, turns.count < 3 else { return }
        turns.append(new)
    }

    mutating func step<R: RandomNumberGenerator>(using random: inout R) -> Outcome {
        guard !isOver else { return .died }
        if !turns.isEmpty { direction = turns.removeFirst() }
        let move = direction.step
        let head = Point(x: snake[0].x + move.dx, y: snake[0].y + move.dy)
        let eats = head == food
        // The tail moves out of the way unless the snake is growing.
        let body = eats ? snake[...] : snake.dropLast()
        guard head.x >= 0, head.x < columns, head.y >= 0, head.y < rows, !body.contains(head) else {
            isOver = true
            return .died
        }
        snake = [head] + body
        guard eats else { return .moved }
        score += 1
        placeFood(using: &random)
        return .ate
    }

    private mutating func placeFood<R: RandomNumberGenerator>(using random: inout R) {
        let taken = Set(snake)
        let free = (0..<rows).flatMap { y in (0..<columns).map { Point(x: $0, y: y) } }.filter { !taken.contains($0) }
        if let spot = free.randomElement(using: &random) { food = spot } else { isOver = true }
    }

    /// Seconds between steps: quicker as the snake grows.
    var interval: Double { max(0.055, 0.13 - Double(score) * 0.003) }
}

// MARK: - Playing

@MainActor
final class SnakeModel: ObservableObject {
    static let shared = SnakeModel()

    enum State { case ready, playing, paused, over }

    @Published private(set) var game = SnakeGame()
    @Published private(set) var state: State = .ready
    @Published private(set) var best: Int
    private var timer: Timer?
    private var random = SystemRandomNumberGenerator()
    private static let bestKey = "snakeBest"

    private init() {
        best = UserDefaults.standard.integer(forKey: Self.bestKey)
    }

    /// Arrow keys or WASD steer, Space pauses, Return starts again.
    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let direction: SnakeGame.Direction?
        switch Int(event.keyCode) {
        case kVK_UpArrow, kVK_ANSI_W: direction = .up
        case kVK_DownArrow, kVK_ANSI_S: direction = .down
        case kVK_LeftArrow, kVK_ANSI_A: direction = .left
        case kVK_RightArrow, kVK_ANSI_D: direction = .right
        case kVK_Space:
            spaceBar()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if state == .over || state == .ready { newGame() }
            return true
        default: direction = nil
        }
        guard let direction else { return false }
        if state == .over { return true }
        game.turn(direction)
        if state != .playing { play() }
        return true
    }

    func spaceBar() {
        switch state {
        case .playing: pause()
        case .paused, .ready: play()
        case .over: newGame()
        }
    }

    func newGame() {
        game = SnakeGame()
        state = .ready
        play()
    }

    func play() {
        guard state != .over else { return }
        state = .playing
        scheduleStep()
    }

    func pause() {
        guard state == .playing else { return }
        state = .paused
        timer?.invalidate()
        timer = nil
    }

    private func scheduleStep() {
        timer?.invalidate()
        let timer = Timer(timeInterval: game.interval, repeats: false) { _ in
            MainActor.assumeIsolated { SnakeModel.shared.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard state == .playing else { return }
        if game.step(using: &random) == .died {
            state = .over
            timer = nil
            if game.score > best {
                best = game.score
                UserDefaults.standard.set(best, forKey: Self.bestKey)
            }
            return
        }
        scheduleStep()
    }
}

// MARK: - View

struct SnakeFlyoutView: View {
    @ObservedObject var model: SnakeModel
    static let cell: CGFloat = 14

    var body: some View {
        let game = model.game
        VStack(spacing: 0) {
            FlyoutHeader(title: "Snake", kind: .snake) {
                Text("Score \(game.score)   Best \(max(model.best, game.score))")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 6)
            }
            Divider().opacity(0.6)

            board(game)
                .frame(width: CGFloat(game.columns) * Self.cell, height: CGFloat(game.rows) * Self.cell)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(alignment: .top) { overlay.padding(.top, 12) }
                .padding(.top, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Snake board, score \(game.score)")
                .onTapGesture { model.spaceBar() }

            Text("Arrow keys or WASD to steer · Space to pause")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .onDisappear { model.pause() }
    }

    private func board(_ game: SnakeGame) -> some View {
        Canvas { context, size in
            let cell = Self.cell
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.05)))
            // A faint chequer, so you can judge distances.
            for y in 0..<game.rows {
                for x in 0..<game.columns where (x + y) % 2 == 0 {
                    context.fill(Path(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell)),
                                 with: .color(.primary.opacity(0.025)))
                }
            }
            let food = CGRect(x: CGFloat(game.food.x) * cell, y: CGFloat(game.food.y) * cell, width: cell, height: cell)
            context.fill(Path(ellipseIn: food.insetBy(dx: 2.5, dy: 2.5)), with: .color(Color(nsColor: .systemRed)))
            for (index, point) in game.snake.enumerated() {
                let rect = CGRect(x: CGFloat(point.x) * cell, y: CGFloat(point.y) * cell, width: cell, height: cell)
                let fade = 1 - min(0.45, Double(index) * 0.02)
                context.fill(Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: index == 0 ? 4.5 : 3),
                             with: .color(Color.accentColor.opacity(fade)))
            }
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch model.state {
        case .playing:
            EmptyView()
        case .ready:
            banner("Press an arrow key to start")
        case .paused:
            banner("Paused · Space to carry on")
        case .over:
            banner("Game over · Space to play again")
        }
    }

    private func banner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(.regularMaterial))
    }
}

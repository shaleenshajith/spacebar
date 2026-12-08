import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

struct TodoItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var isDone = false
    var created = Date()
    var completed: Date?
}

@MainActor
final class TodoModel: ObservableObject {
    static let shared = TodoModel()

    /// Open and done tasks together, in the order you put them.
    @Published private(set) var items: [TodoItem] = []
    /// What's typed in the "Add a task" field.
    @Published var draft = ""
    /// The task being renamed, if any.
    @Published var editingID: UUID?
    @Published var showCompleted: Bool {
        didSet { UserDefaults.standard.set(showCompleted, forKey: Self.showCompletedKey) }
    }

    private static let itemsKey = "todoItems"
    private static let showCompletedKey = "todoShowCompleted"

    private init() {
        showCompleted = UserDefaults.standard.object(forKey: Self.showCompletedKey) as? Bool ?? true
        if let data = UserDefaults.standard.data(forKey: Self.itemsKey),
           let saved = try? JSONDecoder().decode([TodoItem].self, from: data) {
            items = saved
        }
    }

    var openItems: [TodoItem] { items.filter { !$0.isDone } }

    /// Most recently finished first.
    var doneItems: [TodoItem] {
        items.filter(\.isDone).sorted { ($0.completed ?? .distantPast) > ($1.completed ?? .distantPast) }
    }

    var openCount: Int { items.reduce(0) { $0 + ($1.isDone ? 0 : 1) } }

    func addDraft() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        items.append(TodoItem(title: title))
        draft = ""
        save()
    }

    func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isDone.toggle()
        items[index].completed = items[index].isDone ? Date() : nil
        save()
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].title = trimmed
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clearCompleted() {
        items.removeAll(where: \.isDone)
        save()
    }

    /// Swaps an open task with the open task above (-1) or below (+1) it.
    func move(_ id: UUID, by offset: Int) {
        let open = openItems
        guard let position = open.firstIndex(where: { $0.id == id }), open.indices.contains(position + offset),
              let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == open[position + offset].id }) else { return }
        items.swapAt(from, to)
        save()
    }

    /// Puts a task where another one is (drag and drop).
    func move(_ id: UUID, before target: UUID) {
        guard id != target, let from = items.firstIndex(where: { $0.id == id }),
              items.contains(where: { $0.id == target }) else { return }
        let item = items.remove(at: from)
        let to = items.firstIndex(where: { $0.id == target }) ?? items.endIndex
        items.insert(item, at: from <= to ? to + 1 : to)
        save()
    }

    func moveToTop(_ id: UUID) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        items.insert(items.remove(at: from), at: 0)
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: Self.itemsKey)
    }
}

// MARK: - Views

struct TodoFlyoutView: View {
    @ObservedObject var model: TodoModel
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("To Do")
                    .font(.system(size: 13, weight: .semibold))
                Text(model.openCount == 0 ? "All done" : "\(model.openCount) left")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                FlyoutPinButton(kind: .todo)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)

            addField
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            Divider().opacity(0.6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let open = model.openItems
                    let done = model.doneItems
                    if open.isEmpty && done.isEmpty {
                        Text("Nothing to do. Add a task above.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                    ForEach(Array(open.enumerated()), id: \.element.id) { index, item in
                        TodoRow(item: item, model: model, position: (index == 0, index == open.count - 1))
                            .onDrag { TodoDrag.begin(item.id) }
                            .onDrop(of: [.utf8PlainText], delegate: TodoDropDelegate(target: item.id, model: model))
                    }
                    if !done.isEmpty {
                        completedHeader(count: done.count)
                        if model.showCompleted {
                            ForEach(done) { item in
                                TodoRow(item: item, model: model, position: nil)
                            }
                        }
                    }
                }
                .padding(6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .defaultFocus($addFocused, true)
        .onAppear {
            addFocused = true
            DispatchQueue.main.async { addFocused = true }
        }
    }

    private var addField: some View {
        HStack(spacing: 7) {
            LucideIcon(.plus, size: 14)
                .foregroundStyle(.secondary)
            TextField("Add a task", text: $model.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($addFocused)
                .onSubmit { model.addDraft() }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(addFocused ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.1), lineWidth: 1)
        )
    }

    private func completedHeader(count: Int) -> some View {
        HStack(spacing: 4) {
            Button { withAnimation(.easeOut(duration: 0.15)) { model.showCompleted.toggle() } } label: {
                HStack(spacing: 5) {
                    LucideIcon(.chevronRight, size: 11, weight: 2.75)
                        .rotationEffect(.degrees(model.showCompleted ? 90 : 0))
                    Text("Completed  \(count)")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Clear") { withAnimation(.easeOut(duration: 0.15)) { model.clearCompleted() } }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Color.accentColor)
                .help("Delete completed tasks")
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

private struct TodoRow: View {
    let item: TodoItem
    @ObservedObject var model: TodoModel
    /// For open tasks: whether it's first and last, for Move Up/Down.
    let position: (isFirst: Bool, isLast: Bool)?
    @State private var hover = false
    @State private var editText = ""
    @FocusState private var editFocused: Bool
    /// Just ticked: shown as done for a moment before it moves to Completed.
    @State private var ticking = false

    private var isEditing: Bool { model.editingID == item.id }
    private var showsDone: Bool { item.isDone || ticking }

    /// Ticking a task shows the tick where you clicked, then moves the task to
    /// Completed. Clicking again before it moves keeps it open.
    private func tick() {
        if item.isDone {
            withAnimation(.easeOut(duration: 0.15)) { model.toggle(item.id) }
            return
        }
        if ticking {
            withAnimation(.easeOut(duration: 0.12)) { ticking = false }
            return
        }
        withAnimation(.easeOut(duration: 0.12)) { ticking = true }
        let id = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard ticking else { return }
            withAnimation(.easeOut(duration: 0.2)) { model.toggle(id) }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: tick) {
                LucideIcon(showsDone ? .circleCheck : .circle, size: 17)
                    .foregroundStyle(showsDone ? Color.accentColor : Color.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(showsDone ? "Mark as not done" : "Mark as done")
            .accessibilityLabel(showsDone ? "Mark as not done" : "Mark as done")

            if isEditing {
                TextField("Task", text: $editText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($editFocused)
                    .onSubmit(commit)
                    .onAppear {
                        editText = item.title
                        DispatchQueue.main.async { editFocused = true }
                    }
                    .onChange(of: editFocused) { _, focused in
                        if !focused && isEditing { commit() }
                    }
            } else {
                Text(item.title)
                    .font(.system(size: 13))
                    .strikethrough(showsDone)
                    .foregroundStyle(showsDone ? Color.secondary : Color.primary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.editingID = item.id }
                    .help("Double-click to edit")
            }

            if hover && !isEditing {
                Button { withAnimation(.easeOut(duration: 0.15)) { model.delete(item.id) } } label: {
                    LucideIcon(.x, size: 13, weight: 2.25)
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Delete")
                .accessibilityLabel("Delete")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.07 : 0))
        )
        .onHover { hover = $0 }
        .contextMenu {
            Button(item.isDone ? "Mark as Not Done" : "Mark as Done", action: tick)
            Button("Edit") { model.editingID = item.id }
            if let position {
                Divider()
                Button("Move to Top") { model.moveToTop(item.id) }.disabled(position.isFirst)
                Button("Move Up") { model.move(item.id, by: -1) }.disabled(position.isFirst)
                Button("Move Down") { model.move(item.id, by: 1) }.disabled(position.isLast)
            }
            Divider()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.title, forType: .string)
            }
            Button("Delete") { model.delete(item.id) }
        }
    }

    private func commit() {
        model.rename(item.id, to: editText)
        model.editingID = nil
    }
}

// MARK: - Reordering

/// Drag and drop between open tasks. Like pinned apps in the Start menu, the
/// drag carries data only Spacebar can read.
@MainActor
enum TodoDrag {
    static var dragging: UUID?

    static func begin(_ id: UUID) -> NSItemProvider {
        dragging = id
        let provider = NSItemProvider()
        let text = id.uuidString
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .ownProcess) { completion in
            completion(Data(text.utf8), nil)
            return nil
        }
        return provider
    }
}

private struct TodoDropDelegate: DropDelegate {
    let target: UUID
    let model: TodoModel

    func validateDrop(info: DropInfo) -> Bool { TodoDrag.dragging != nil }

    func dropEntered(info: DropInfo) {
        guard let dragging = TodoDrag.dragging, dragging != target else { return }
        withAnimation(.easeOut(duration: 0.15)) { model.move(dragging, before: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        TodoDrag.dragging = nil
        return true
    }
}

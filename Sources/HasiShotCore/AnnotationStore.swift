import Foundation

/// Liste der Annotationen mit Change-Log für Undo/Redo. Counter-Nummern ergeben sich aus dem Bestand.
public final class AnnotationStore {
    public enum Change: Equatable {
        case add(Annotation)
        /// Mehrere auf einmal (z. B. „Schnell schwärzen“) — ein Undo nimmt alle zurück.
        case addMany([Annotation])
        case removeLast(count: Int, [Annotation])
        case insert(index: Int, Annotation)
        case remove(index: Int, Annotation)
        case replace(index: Int, old: Annotation, new: Annotation)
    }

    public private(set) var annotations: [Annotation]
    private var undoStack: [Change] = []
    private var redoStack: [Change] = []
    public private(set) var nextCounter: Int = 1

    public init(annotations: [Annotation] = []) {
        self.annotations = annotations
        recount()
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func add(_ annotation: Annotation) { apply(.add(annotation)) }

    /// Mehrere Annotationen als ein Schritt. Leere Liste: nichts passiert, kein Undo-Eintrag.
    public func addAll(_ list: [Annotation]) {
        guard !list.isEmpty else { return }
        apply(.addMany(list))
    }

    /// Ersetzt den Bestand komplett und verwirft Undo/Redo (z. B. nach Zuschneiden).
    public func reset(_ annotations: [Annotation]) {
        self.annotations = annotations
        undoStack.removeAll()
        redoStack.removeAll()
        recount()
    }

    public func remove(at index: Int) {
        guard annotations.indices.contains(index) else { return }
        apply(.remove(index: index, annotations[index]))
    }

    public func replace(at index: Int, with annotation: Annotation) {
        guard annotations.indices.contains(index), annotations[index] != annotation else { return }
        apply(.replace(index: index, old: annotations[index], new: annotation))
    }

    public func undo() {
        guard let change = undoStack.popLast() else { return }
        perform(inverse(of: change))
        redoStack.append(change)
    }

    public func redo() {
        guard let change = redoStack.popLast() else { return }
        perform(change)
        undoStack.append(change)
    }

    private func apply(_ change: Change) {
        perform(change)
        undoStack.append(change)
        redoStack.removeAll()
    }

    private func perform(_ change: Change) {
        switch change {
        case .add(let a): annotations.append(a)
        case .addMany(let list): annotations.append(contentsOf: list)
        case .removeLast(let n, _): annotations.removeLast(min(n, annotations.count))
        case .insert(let i, let a): annotations.insert(a, at: min(i, annotations.count))
        case .remove(let i, _): if annotations.indices.contains(i) { annotations.remove(at: i) }
        case .replace(let i, _, let new): if annotations.indices.contains(i) { annotations[i] = new }
        }
        recount()
    }

    private func inverse(of change: Change) -> Change {
        switch change {
        case .add(let a): return .remove(index: annotations.count - 1, a)
        case .addMany(let list): return .removeLast(count: list.count, list)
        case .removeLast(_, let list): return .addMany(list)
        case .insert(let i, let a): return .remove(index: i, a)
        case .remove(let i, let a): return .insert(index: i, a)
        case .replace(let i, let old, let new): return .replace(index: i, old: new, new: old)
        }
    }

    private func recount() {
        let highest = annotations.compactMap { a -> Int? in
            if case .counter(_, let n, _) = a { return n }
            return nil
        }.max() ?? 0
        nextCounter = highest + 1
    }
}

import Foundation

/// Progress through a call plan's ordered stages. Drives the progress rail.
public struct StageProgress: Equatable, Sendable {
    public enum State: Equatable, Sendable { case done, current, upcoming }

    public private(set) var stages: [String]
    public private(set) var completed: Set<Int> = []

    public init(stages: [String]) {
        self.stages = stages
    }

    /// The first stage not yet covered. Nil when everything is done.
    public var currentIndex: Int? {
        stages.indices.first { !completed.contains($0) }
    }

    public func state(at index: Int) -> State {
        if completed.contains(index) { return .done }
        return index == currentIndex ? .current : .upcoming
    }

    /// e.g. "2/6": stages covered out of total.
    public var counter: String { "\(completed.count)/\(stages.count)" }

    public mutating func markCovered(_ index: Int) {
        guard stages.indices.contains(index) else { return }
        completed.insert(index)
    }

    /// Matches a stage name reported by the model (case-insensitive).
    @discardableResult
    public mutating func markCovered(named name: String) -> Bool {
        guard let index = stages.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            return false
        }
        markCovered(index)
        return true
    }

    /// Manual override from clicking a dot.
    public mutating func toggle(_ index: Int) {
        guard stages.indices.contains(index) else { return }
        if completed.contains(index) { completed.remove(index) } else { completed.insert(index) }
    }
}

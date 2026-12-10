import Foundation
import Observation
import SwiftUI
import UIKit

/// Keeps a just-checked item where it is for a moment before it moves to "Picked up",
/// so the row under the user's finger doesn't jump away (and the next row doesn't slide
/// under the finger). The row shows as checked immediately; only the move waits.
@Observable
@MainActor
final class CompletionSettler {
    /// Completed items that should still be drawn in their open position.
    private(set) var settlingIds: Set<UUID> = []

    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    private let delay: Duration

    nonisolated init(delay: Duration = .milliseconds(1200)) {
        self.delay = delay
    }

    func contains(_ item: GroceryItem) -> Bool {
        settlingIds.contains(item.id)
    }

    /// Call after an item's completion state changed.
    func itemToggled(_ item: GroceryItem) {
        let id = item.id
        tasks[id]?.cancel()
        tasks[id] = nil
        guard item.isCompleted else {
            // Un-checked while settling: it simply stays in the open list.
            settlingIds.remove(id)
            return
        }
        settlingIds.insert(id)
        tasks[id] = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.finish(id)
        }
    }

    /// Moves everything that is still waiting (e.g. when leaving the screen).
    func settleAll() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
        settlingIds.removeAll()
    }

    private func finish(_ id: UUID) {
        tasks[id] = nil
        if UIAccessibility.isReduceMotionEnabled {
            settlingIds.remove(id)
        } else {
            withAnimation(.easeInOut(duration: 0.3)) { _ = settlingIds.remove(id) }
        }
    }
}

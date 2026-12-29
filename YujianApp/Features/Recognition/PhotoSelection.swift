import Foundation

/// A generation is valid through diagnostics, even after the preview image is published.
struct PhotoSelection: Sendable {
    private var generation: UUID?

    mutating func begin() -> UUID {
        let token = UUID()
        generation = token
        return token
    }

    func owns(_ token: UUID) -> Bool {
        generation == token && !Task.isCancelled
    }

    mutating func finish(_ token: UUID) {
        if generation == token { generation = nil }
    }

    mutating func invalidate() { generation = nil }
}

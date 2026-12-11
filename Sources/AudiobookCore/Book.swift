import Foundation

public struct Book: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public internal(set) var title: String
    public let audioFilePath: String
    public internal(set) var duration: TimeInterval?
    public internal(set) var position: TimeInterval = 0
    public internal(set) var lastPlayed: Date?
    public internal(set) var folderID: UUID?
}

public enum PlaybackTime {
    public static let skipInterval: TimeInterval = 15

    public static func clamp(_ position: TimeInterval, duration: TimeInterval?) -> TimeInterval {
        let position = position.isFinite ? max(0, position) : 0
        guard let duration = knownDuration(duration) else { return position }
        return min(position, duration)
    }

    public static func knownDuration(_ duration: TimeInterval?) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }
}

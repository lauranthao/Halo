import Foundation

/// Playback-platform helpers: only the resume-position rule survives.
/// Cross-platform version lookup, preferred-version fallback and the
/// in-place platform switch were removed: a song the listener's own
/// platform will not play is not fetched from another platform.
@MainActor
final class PlaybackPlatforms: ObservableObject {
    static let shared = PlaybackPlatforms()

    /// Position to resume at on `newTrack` so the switch lands at the
    /// same musical place: the fraction through the old song, applied
    /// to the new song's length, clamped to its last second (§10.4d).
    /// Pure, so the tests can pin it without a player.
    static func clampedResumePosition(currentPosition: TimeInterval, currentDuration: TimeInterval, newDuration: TimeInterval) -> TimeInterval {
        guard currentDuration > 0, newDuration > 0 else { return 0 }
        let fraction = max(0, min(1, currentPosition / currentDuration))
        return min(fraction * newDuration, max(0, newDuration - 1))
    }
}

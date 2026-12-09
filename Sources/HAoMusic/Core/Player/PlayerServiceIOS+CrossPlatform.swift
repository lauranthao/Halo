#if os(iOS)
import AVFoundation
import Foundation

// PlayerServiceIOS+CrossPlatform.swift — FM on another platform and
// the stall watchdog that re-resolves when playback stalls.

@MainActor
extension PlayerService {
    // MARK: - FM roaming (growth item)

    /// Starts personal FM on `provider`, without switching the
    /// account: the FM session roams while the rest of the app stays
    /// on the current platform. The FM page shows whose FM is
    /// playing (explicit display is part of the feature — the
    /// listener must know the FM is not the current platform's).
    func startFM(provider: MusicProvider) {
        fmProvider = provider
        if provider == .qq { PlatformMusicAPI.shared.resetQQFM() }
        qishuiFeedState = nil
        fmUpcoming = []
        recordRecent(.fm)
        isFMMode = true
        shuffleEnabled = false
        repeatMode = .off
        queue = []
        shuffledQueue = []
        playNextList = []
        currentIndex = -1
        source = .none
        Task { await fmAdvance(manual: true) }
        persistState()
    }

    // MARK: - Stall watchdog (Phase 0 QQ gap)

    /// One 0.2 s time-observer tick's stall check. Fires
    /// openAnotherSource once per track when the installed item has
    /// not advanced for 10 s while playing: the "一直缓冲" case the
    /// resolve chain never saw, because the item was already
    /// installed. 10 s sits just under the resolve path's own 12 s
    /// outcome timeout, so a genuinely slow start still gets its
    /// chance before the fallback re-resolves from another source.
    /// Pure apart from the fired fallback, so the tests pin the
    /// timing rule on the predicate below.
    func checkPlaybackStall(at seconds: TimeInterval) {
        guard isPlaying, let track = currentTrack, engine.currentItem != nil else {
            stallSince = nil
            return
        }
        if stallTrackID != track.id {
            stallTrackID = track.id
            stallLastPosition = seconds
            stallSince = nil
            return
        }
        let advanced = abs(seconds - stallLastPosition) >= 0.1
        if advanced {
            stallLastPosition = seconds
            stallSince = nil
            return
        }
        let since = stallSince ?? ContinuousClock.now
        stallSince = since
        guard Self.isStalled(positionAdvanced: advanced, elapsed: since.duration(to: .now)) else { return }
        guard stallFallbackTrackID != track.id else { return }
        stallFallbackTrackID = track.id
        stallSince = nil
        openAnotherSource(track: track, generation: resolveGeneration, error: nil,
                          requiresActivePlayback: true, resumeAt: seconds)
    }

    /// The stall rule without the player attached: true when a track
    /// playing with an item installed has not advanced `threshold`
    /// seconds. The tests pin the boundary on this; the live check
    /// above calls it.
    static func isStalled(positionAdvanced: Bool, elapsed: Duration, threshold: Duration = .seconds(10)) -> Bool {
        !positionAdvanced && elapsed >= threshold
    }
}
#endif

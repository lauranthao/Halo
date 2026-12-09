#if os(iOS)
import CarPlay
import Combine
import AVFoundation
import Foundation
import OSLog
import UIKit

// PlayerServiceIOS+AudioSession.swift — split from PlayerServiceIOS.swift (0.3.0 Phase 10 B-leg).
// Audio session (interruptions, route changes, media-services reset) of the @MainActor PlayerService.
// Method bodies are verbatim from the original file; only access levels
// were widened from `private` to internal, so these extensions can be
// reached from the other PlayerServiceIOS+*.swift files. No behaviour changed.

@MainActor
extension PlayerService {
    // MARK: - Audio session (interruptions, route changes, media-services reset)

    /// The one place the audio session category is set. Mixing needs the
    /// default policy: `.longFormAudio` and `.mixWithOthers` cannot coexist,
    /// so switching to mixing drops the policy back to `.default`; switching
    /// off restores the long-form session this app started with.
    func setSessionCategory(mixing: Bool) throws {
        try AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .default,
            policy: mixing ? .default : .longFormAudio,
            options: mixing ? .mixWithOthers : [])
    }

    /// Applies a change of the mix switch to the live session. Changing the
    /// policy can re-route the output, so a playing engine is stopped first
    /// and restarted afterwards; a failed switch writes the toggle back to
    /// the value the session still has, so the UI snaps back by itself.
    func applyMixSetting() {
        let mixing = SettingsManager.shared.mixWithOtherApps
        guard mixing != sessionMixesWithOthers else { return }
        let wasPlaying = isPlaying
        if wasPlaying { engine.pause() }
        do {
            try setSessionCategory(mixing: mixing)
            sessionMixesWithOthers = mixing
        } catch {
            SettingsManager.shared.mixWithOtherApps = sessionMixesWithOthers
            ToastCenter.shared.show("无法切换播放方式，请稍后重试")
            if wasPlaying { engine.play() }
            return
        }
        if wasPlaying {
            engine.play()
            isPlaying = true
            NowPlayingManager.shared.updateElapsed(progress, rate: 1)
        }
    }

    func handleAudioInterruption(_ note: Notification) {
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            wasPlayingBeforeInterruption = isPlaying
            if isPlaying {
                // The system already silenced us; sync our state and UI.
                isPlaying = false
                NowPlayingManager.shared.updateElapsed(progress, rate: 0)
                persistState()
            }
        case .ended:
            let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            guard wasPlayingBeforeInterruption, options.contains(.shouldResume) else {
                // Not resuming: clear the flag here, or a later interruption
                // that *does* carry .shouldResume would revive a song the
                // listener already paused by hand (05-F09).
                wasPlayingBeforeInterruption = false
                return
            }
            wasPlayingBeforeInterruption = false
            try? AVAudioSession.sharedInstance().setActive(true)
            engine.play()
            isPlaying = true
            NowPlayingManager.shared.updateElapsed(progress, rate: 1)
        @unknown default:
            break
        }
    }

    /// Rebuilds the audio session after the media server died (05-F12).
    /// Best effort only: while the server is still lost the calls fail,
    /// and the reset notice below retries them once it is back.
    func rebuildAudioSession() {
        try? setSessionCategory(mixing: sessionMixesWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Media services reset: the old player item is dead, so resume from
    /// the breakpoint the same way an interruption resumes — re-resolve
    /// and play from `progress`. Paused with a dead item, drop the item
    /// so the next play press re-resolves instead of no-op playing it.
    func handleMediaServicesReset() {
        rebuildAudioSession()
        guard let track = currentTrack else { return }
        if isPlaying {
            startPlaying(track, resumeAt: progress, manual: false)
        } else if engine.currentItem != nil {
            engine.replaceCurrentItem(with: nil)
            releaseCurrentPlaybackResources()
        }
    }
}
#endif

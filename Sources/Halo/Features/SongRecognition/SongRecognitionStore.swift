#if os(iOS)
import AVFoundation
import Combine
import Foundation
import UIKit

/// Song recognition (microphone path first).
///
/// End to end: the mic feeds a ring sample buffer, the
/// buffer is resampled to 8 kHz mono, NetEase's afp fingerprint runs
/// in a WKWebView over the bundled afp.js + afp.wasm.js (MIT, from
/// @neteaseapireborn/api 4.29.7 — bundled without modification,
/// license + notice in Resources/AudioFingerprint), and the
/// fingerprint is matched by NetEase's public audio_match endpoint
/// (anonymous GET, no login). The match decodes straight into an HAo
/// Track — no search round trip, no ShazamKit anywhere.
///
/// Why no ShazamKit (2026-12-06, chen: 听歌识曲 error 202): the app
/// ships unsigned via TrollStore, and ShazamKit's catalog refuses
/// every match (error 202, SHErrorCodeMatchAttemptFailed) without
/// the App ID service grant + a provisioning profile. The mic half
/// worked all along — prompt, listening, capture — only the catalog
/// match failed. chen 22:10 拍板: 用网易指纹就好, 不花钱.
///
/// Flow: idle → requestingPermission → listening (first match
/// attempt at 3s of captured audio, then every 3s) → matching →
/// matched / noMatch / failed. The player's own output would
/// dominate the mic, so recognition pauses HAo playback on start
/// and does not resume it.
@MainActor
final class SongRecognitionStore: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle
        case requestingPermission
        case listening(seconds: Int)
        case matching
        case matched
        case noMatch
        case failed(message: String, opensSettings: Bool)

        var isWorking: Bool {
            switch self {
            case .requestingPermission, .listening, .matching: true
            case .idle, .matched, .noMatch, .failed: false
            }
        }
    }

    /// Match attempts run every `queryInterval` seconds of captured
    /// audio; give up at `giveUpSeconds`.
    static let queryInterval = 3
    static let giveUpSeconds = 15

    @Published private(set) var phase: Phase = .idle
    /// The afp match as an HAo track, if one was found.
    @Published private(set) var haoTrack: Track?

    // The recorder makes a fresh AVAudioEngine per start and drops
    // it on stop; this store reused one engine across starts, and a
    // stop/start cycle on the same engine is the remaining crash shape
    // (2026-12-06,
    // chen: 听歌识曲还是闪退 — the 71f34a8 delegate hop was not enough).
    private let recorder = SongRecognitionAudioRecorder()
    private let fingerprintGenerator = NeteaseAudioFingerprintGenerator()
    private var captureTask: Task<Void, Never>?
    private var generation = 0

    func start() {
        guard !phase.isWorking else { return }
        // Start awaits the previous recognition task before
        // starting a new one, so an earlier capture finishes its
        // cleanup instead of overlapping the new tap/session.
        let previousTask = captureTask
        captureTask?.cancel()
        captureTask = nil
        generation &+= 1
        let currentGeneration = generation
        haoTrack = nil
        phase = .requestingPermission

        // The permission flow (SongRecognitionAudioRecorder.
        // ensureMicrophonePermission): the iOS 17+ AVAudioApplication
        // API, with the state checked first — granted goes straight
        // on, denied fails with the Settings prompt, undetermined
        // asks. The old AVAudioSession.requestRecordPermission call
        // never showed the prompt on iOS 26 (2026-12-06, chen:
        // 权限我没给啊) and its completion came back granted, so
        // the flow fell through to the format guard and reported
        // 麦克风不可用 instead of asking. AVAudioApplication is
        // iOS 17+, so iOS 16 keeps the session API behind the
        // availability check.
        captureTask = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self, self.generation == currentGeneration else { return }
            let granted: Bool
            if #available(iOS 17.0, *) {
                switch AVAudioApplication.shared.recordPermission {
                case .granted:
                    granted = true
                case .denied:
                    self.phase = .failed(
                        message: String(localized: "需要麦克风权限才能听歌识曲，请在设置里开启。"),
                        opensSettings: true)
                    return
                case .undetermined:
                    granted = await withCheckedContinuation { continuation in
                        AVAudioApplication.requestRecordPermission { isGranted in
                            continuation.resume(returning: isGranted)
                        }
                    }
                @unknown default:
                    self.phase = .failed(
                        message: String(localized: "需要麦克风权限才能听歌识曲，请在设置里开启。"),
                        opensSettings: true)
                    return
                }
            } else {
                granted = await withCheckedContinuation { continuation in
                    AVAudioSession.sharedInstance().requestRecordPermission { isGranted in
                        continuation.resume(returning: isGranted)
                    }
                }
            }
            guard granted else {
                self.phase = .failed(
                    message: String(localized: "需要麦克风权限才能听歌识曲，请在设置里开启。"),
                    opensSettings: true)
                return
            }
            guard self.generation == currentGeneration else { return }
            self.beginCapture(generation: currentGeneration)
        }
    }

    /// Stops a running recognition and returns to idle. A finished
    /// result is kept — use `reset()` to listen again.
    func cancel() {
        let wasWorking = phase.isWorking
        generation &+= 1
        captureTask?.cancel()
        captureTask = nil
        stopEngine()
        if wasWorking { phase = .idle }
    }

    /// Back to idle, clearing the last result.
    func reset() {
        cancel()
        haoTrack = nil
        phase = .idle
    }

    /// Plays the matched song from HAo's catalog. No-op when there is
    /// no match (the view hides the button then).
    func playMatched() {
        guard let haoTrack else { return }
        PlayerService.shared.play(tracks: [haoTrack], source: .none)
    }

    // MARK: - Capture

    private func beginCapture(generation: Int) {
        // Our own output would dominate the mic: pause, do not resume.
        PlayerService.shared.pause()
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.recognize(generation: generation)
        }
    }

    /// The recognize loop: attempts are
    /// driven by ACTUAL captured audio, not wall-clock seconds.
    /// `waitForSnapshot` polls the ring buffer until it holds the
    /// seconds the next query needs (first query at 3s, then every
    /// 3s of new audio), so a slow engine/session start cannot make
    /// the run attempt with less audio than intended — or silently
    /// skip the attempt and wait out the full 15s for a no-match.
    /// The old HAo loop counted wall-clock seconds on a 1s ticker
    /// and snapshotted at 6s/12s whatever the buffer held, and the
    /// ticker blocked on the slow attempt (fingerprint + up to 20s
    /// of network), so attempts drifted later than their nominal
    /// marks. The 15s cap is HAo's (the default one-shot is 6s);
    /// the mechanism — query interval, snapshot wait, limit handling
    /// — is unchanged. The match still decodes straight into an HAo
    /// Track (no song-details round trip); Track only requires `id`.
    private func recognize(generation currentGeneration: Int) async {
        defer {
            if generation == currentGeneration { captureTask = nil }
        }
        do {
            try recorder.start(maximumDuration: Self.giveUpSeconds)
            defer {
                if generation == currentGeneration { stopEngine() }
            }
            try Task.checkCancellation()
            guard generation == currentGeneration else { return }

            phase = .listening(seconds: 0)
            var nextQueryDuration = min(
                Self.queryInterval,
                Self.giveUpSeconds
            )

            while true {
                let snapshot = try await waitForSnapshot(
                    minimumTotalDuration: nextQueryDuration
                )
                try Task.checkCancellation()
                guard generation == currentGeneration else { return }
                phase = .listening(seconds: snapshot.totalDuration)

                if snapshot.reachedLimit {
                    recorder.stop()
                }
                phase = .matching

                let fingerprint = try await fingerprintGenerator.generate(
                    from: snapshot.samples
                )
                guard generation == currentGeneration else { return }
                let candidates = try await MusicAPI.audioMatches(
                    fingerprint: fingerprint,
                    duration: snapshot.duration
                )
                try Task.checkCancellation()
                guard generation == currentGeneration else { return }

                if let track = candidates.first(where: { $0.song.id > 0 })?.song {
                    haoTrack = track
                    phase = .matched
                    return
                }

                if snapshot.reachedLimit {
                    phase = .noMatch
                    return
                }

                phase = .listening(seconds: snapshot.totalDuration)
                let nextDuration =
                    snapshot.totalDuration + Self.queryInterval
                nextQueryDuration = min(
                    Self.giveUpSeconds,
                    nextDuration
                )
            }
        } catch is CancellationError {
            // cancel()/start() bump the generation before cancelling,
            // so this only runs for a bare cancellation: leave the
            // phase the cancel already set.
            guard generation == currentGeneration else { return }
            phase = .idle
        } catch {
            guard generation == currentGeneration else { return }
            phase = .failed(message: humanMessage(for: error), opensSettings: false)
        }
    }

    /// `waitForSnapshot`: poll the recorder every 100ms until
    /// the buffer holds the seconds the next query needs, or the
    /// recording limit is reached. A dead mic (nothing captured for
    /// queryInterval + 4s) fails loudly as a timeout instead of
    /// waiting out the run and reporting a no-match.
    private func waitForSnapshot(
        minimumTotalDuration: Int
    ) async throws -> SongRecognitionAudioSnapshot {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(
            by: .seconds(Self.queryInterval + 4)
        )

        while true {
            try Task.checkCancellation()
            if let snapshot = try recorder.snapshot(),
               snapshot.totalDuration >= minimumTotalDuration
                    || snapshot.reachedLimit {
                return snapshot
            }
            guard clock.now < deadline else {
                throw SongRecognitionRecordingError.recordingTimedOut
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func stopEngine() {
        // Teardown order is removeTap first, then stop: stopping with
        // the tap still installed leaves the tap behind and can keep
        // the engine alive (2026-12-06). The recorder owns the fresh
        // engine per start and drops it here; its stop also
        // deactivates the session.
        recorder.stop()
        try? AVAudioSession.sharedInstance().setActive(
            false, options: .notifyOthersOnDeactivation)
        // Restore the playback session (2026-12-06, no-sound fix):
        // beginCapture switched the SHARED session to the record
        // category for the mic, and every recognition finish landed
        // here with the session deactivated and the record category
        // still set — after that every song "played" (rate 1,
        // progress UI alive) with no sound, and on Bluetooth the
        // record category forced the quiet HFP mono profile. The
        // player never re-activates the session on its play path
        // (only init / mix toggle / media-services rebuild do), so
        // the restore has to happen here, on every terminal path —
        // match, no-match, error, cancel, and the beginCapture failure.
        try? PlayerService.shared.setSessionCategory(
            mixing: PlayerService.shared.sessionMixesWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Human Chinese for a recognition failure. A raw system error
    /// string (English, e.g. a URLSession or WebKit message) must
    /// never reach the panel — chen's 202 screen showed exactly
    /// that, and it reads as a crash to a user.
    private func humanMessage(for error: Error) -> String {
        if let fingerprintError = error as? NeteaseAudioFingerprintError {
            return fingerprintError.errorDescription ?? String(localized: "识别失败，请再试一次")
        }
        if error is URLError {
            return String(localized: "网络异常，请检查网络后重试")
        }
        if let recordingError = error as? SongRecognitionRecordingError {
            return recordingError.errorDescription ?? String(localized: "识别失败，请再试一次")
        }
        return String(localized: "识别失败，请再试一次")
    }
}
#endif

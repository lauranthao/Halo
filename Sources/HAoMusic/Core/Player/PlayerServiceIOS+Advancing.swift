#if os(iOS)
import CarPlay
import Combine
import AVFoundation
import Foundation
import OSLog
import UIKit

// PlayerServiceIOS+Advancing.swift — split from PlayerServiceIOS.swift (0.3.0 Phase 10 B-leg).
// Advancing to the next track of the @MainActor PlayerService.
// Method bodies are verbatim from the original file; only access levels
// were widened from `private` to internal, so these extensions can be
// reached from the other PlayerServiceIOS+*.swift files. No behaviour changed.

@MainActor
extension PlayerService {
    // MARK: - Advancing to the next track

    func advanceToNext(userInitiated: Bool) {
        // The step is decided once by the shared plan: offline / FM /
        // play-next /
        // queue / Qishui load-more / wait / end. HAo's liked-roam,
        // similar-autoplay and drain live in the .endOfQueue case and
        // in the .queue(0) wrap intercept below — the plan itself
        // stays platform-free.
        let step = PlaybackAdvancePlan.next(
            queueCount: activeQueue.count, currentIndex: currentIndex,
            hasPlayNext: !playNextList.isEmpty, isFM: isFMMode,
            offlineHasCandidates: usesOfflineQueue && !nextCandidates().isEmpty,
            repeatMode: repeatMode, qishuiFeed: source.qishuiFeed,
            isLoadingQishuiFeed: isLoadingQishuiFeed)
        switch step {
        case .offline:
            pendingAutoAdvance = !userInitiated
            advanceOffline()
        case .personalFM:
            Task { await fmAdvance(manual: userInitiated) }
        case .playNext:
            let track = playNextList.removeFirst()
            pendingAutoAdvance = !userInitiated
            startPlaying(track, manual: userInitiated)
        case .queue(let idx):
            // Batch leg A (items 12/13): a liked-roam session reshuffles
            // and loops at a natural tail instead of wrapping — the plan
            // reports a wrap as .queue(0), so intercept a genuine tail
            // wrap (last track, natural end) before wrapping.
            if idx == 0, !userInitiated, isLikedRoam, currentIndex == activeQueue.count - 1 {
                restartLikedRoam()
                return
            }
            currentIndex = idx
            pendingAutoAdvance = !userInitiated
            startPlaying(activeQueue[idx], manual: userInitiated)
        case .loadMoreQishui(let feed):
            loadMoreQishui(feed, userInitiated: userInitiated)
        case .endOfQueue:
            // A Qishui stream never wraps, roams or similar-autoplays
            // past its last loaded song: it just stops.
            if source.qishuiFeed != nil {
                // At the end of the queue: a manual next press
                // says so instead of stopping silently; a natural end
                // just stops (here: drain, the HAo tail state).
                if userInitiated {
                    ToastCenter.shared.show(String(localized: "已经是最后一首了"))
                } else {
                    drainAtTail()
                }
                return
            }
            // Batch leg A (items 12/13): at a natural tail a liked-roam
            // session reshuffles and loops, and similar-autoplay may
            // extend the queue — both only on natural end, never on a
            // manual next press, and never while 心动模式 runs.
            if !userInitiated, isLikedRoam {
                restartLikedRoam()
                return
            }
            if userInitiated {
                ToastCenter.shared.show(String(localized: "已经是最后一首了"))
            } else if shouldSimilarAutoplay {
                trySimilarAutoplay()
            } else {
                drainAtTail()
            }
        case .waitForQishui, .idle:
            break
        }
    }

    /// The Qishui queue ran dry but the stream has more: pause, record the
    /// song that just ended, and load the next batch through the single-flight
    /// continuation.
    private func loadMoreQishui(_ state: QishuiFeedState, userInitiated: Bool) {
        pause()
        qishuiFeedDrained = true
        isLoadingQishuiFeed = true
        qishuiContinuation.record(currentTrack, position: progress)
        let excluded = PlaybackAdvancePlan.qishuiExclusions(
            queue: queue, playNext: playNextList, current: currentTrack)
        qishuiContinuation.load(state, excluding: excluded) { [weak self] result in
            guard let self else { return }
            self.isLoadingQishuiFeed = false
            let message: String
            switch result {
            case .success(let batch):
                self.source = self.source.withQishuiFeed(batch.state)
                let tracks = batch.tracks
                if !tracks.isEmpty {
                    self.queue.append(contentsOf: tracks)
                    if self.shuffleEnabled { self.shuffledQueue.append(contentsOf: tracks) }
                    self.advanceToNext(userInitiated: userInitiated)
                    return
                }
                message = String(localized: "汽水暂时没有新的推荐歌曲")
            case .failure(let error):
                message = error.localizedDescription
            }
            self.persistState()
            ToastCenter.shared.show(message)
        }
    }

    /// The natural-end stopped state: drain the spent item so a later
    /// play press re-resolves from the top instead of no-op playing a
    /// spent item (and opening a fresh reporting session for a song
    /// already heard whole), and reset the clock so it restarts clean.
    private func drainAtTail() {
        isPlaying = false
        progress = 0
        engine.replaceCurrentItem(with: nil)
        releaseCurrentPlaybackResources()
        NowPlayingManager.shared.updateElapsed(progress, rate: 0)
        persistState()
        // Batch leg A item 5: the queue ended — no song to show.
        endLyricOutputs()
    }

    /// Item 12: reshuffle the liked queue and restart from its new head.
    private func restartLikedRoam() {
        guard let first = queue.randomElement() else { drainAtTail(); return }
        reshuffle(keeping: first)
        currentIndex = 0
        pendingAutoAdvance = true
        startPlaying(activeQueue[0], manual: false)
    }

    /// Item 13: whether similar-autoplay may extend the queue at a
    /// natural tail — setting on, not a roam session, not 心动模式
    /// (`.heartbeat` context), and a track actually ended.
    private var shouldSimilarAutoplay: Bool {
        SettingsManager.shared.similarAutoplay
            && !isLikedRoam
            && currentContext?.kind != .heartbeat
            && currentTrack != nil
    }

    /// Item 13: fetch songs similar to the track that just ended and
    /// append them to the queue, continuing into the first one. On
    /// failure or an empty result, drain exactly as the old tail did.
    /// A Kugou/Qishui/Bodian tail throws in similarSongs (NetEase-only
    /// endpoint) and drains — no fake extension, no crash.
    private func trySimilarAutoplay() {
        guard let seed = currentTrack else { drainAtTail(); return }
        let seedID = seed.id
        let knownIDs = Set(activeQueue.map(\.id))
        Task {
            do {
                let candidates = try await MusicAPI.similarSongs(id: seedID, limit: 30)
                    .filter { $0.id != seedID && !knownIDs.contains($0.id) }
                // The user may have started something else while the
                // fetch ran — only continue if this seed is still current.
                guard !candidates.isEmpty, self.currentTrack?.id == seedID else {
                    if self.currentTrack?.id == seedID { self.drainAtTail() }
                    return
                }
                self.queue.append(contentsOf: candidates)
                if self.shuffleEnabled { self.shuffledQueue.append(contentsOf: candidates) }
                guard let nextIndex = self.activeQueue.firstIndex(where: { $0.id == candidates[0].id }) else {
                    self.drainAtTail()
                    return
                }
                self.currentIndex = nextIndex
                self.pendingAutoAdvance = true
                self.startPlaying(self.activeQueue[nextIndex], manual: false)
            } catch {
                if self.currentTrack?.id == seedID { self.drainAtTail() }
            }
        }
    }

    func handleItemEnded() {
        finishPlaybackReporting(completed: true)

        if sleepTimer.consumeEndOfCurrentTrack() {
            progress = duration
            updateLyricsCursor(at: duration)
            pause()
            engine.replaceCurrentItem(with: nil)
            releaseCurrentPlaybackResources()
            return
        }

        if !isPlaying {
            // Ended while paused: the item is spent and no further end
            // event will arrive, so converge to the tail stopped state
            // instead of leaving a dead item behind (01-F10). Draining
            // it sends the next play press down the re-resolve branch,
            // which restarts from the top (see togglePlayPause).
            engine.replaceCurrentItem(with: nil)
            releaseCurrentPlaybackResources()
            NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            persistState()
            return
        }

        if repeatMode == .one, !isFMMode {
            seek(to: 0)
            engine.play()
            isPlaying = true
            beginPlaybackReporting()
            return
        }
        advanceToNext(userInitiated: false)
    }
}
#endif

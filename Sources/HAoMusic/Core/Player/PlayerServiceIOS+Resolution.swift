#if os(iOS)
import CarPlay
import Combine
import AVFoundation
import Foundation
import OSLog
import UIKit

// PlayerServiceIOS+Resolution.swift — split from PlayerServiceIOS.swift (0.3.0 Phase 10 B-leg).
// Source resolution (official chain, then third-party sources) of the @MainActor PlayerService.
// Method bodies are verbatim from the original file; only access levels
// were widened from `private` to internal, so these extensions can be
// reached from the other PlayerServiceIOS+*.swift files. No behaviour changed.

@MainActor
extension PlayerService {
    // MARK: - Source resolution (official chain, then third-party sources)

    func startPlaying(_ track: Track,
                              localLease: OfflinePlaybackLease? = nil, resumeAt: TimeInterval = 0,
                              manual: Bool = false) {
        // A song imported on this device goes on the on-device recent-plays
        // record; it has no platform history to report to (see
        // beginPlaybackReporting).
        if LocalMusicStore.shared.isLocal(track.id) {
            LocalMusicStore.shared.recordPlayed(track.id)
        }
        // Every track start counts once in the local play-count store
        // (Phase 4, 0.3.0) — streamed, downloaded and local alike, no
        // login needed. The same event that records a local track's
        // last-played time, so the play-count rule and the last-played
        // rule agree on what "played" means. A repeat-one loop restarts
        // from seek() and does not pass through here, so it adds no
        // count — the same gap the local recent record has. (macOS has
        // no such hook yet — its startPlaying records no local plays
        // at all; a macOS leg wires it there.)
        PlayCountStore.shared.recordPlayed(track)
        playbackFailure = nil
        // Re-register the track's own platform song in the catalog
        // before resolving, so a track restored from a persisted queue
        // (catalog entry lost) still finds its platform handles.
        PlatformMusicAPI.shared.restore(track)
        offlineScan?.cancel()
        offlineScan = nil
        offlineScanID = UUID()
        offlineIssue = nil
        currentWasAdvanced = pendingAutoAdvance
        pendingAutoAdvance = false
        pendingAudioResourceLoader?.cancel()
        pendingAudioResourceLoader = nil
        // A superseding track cancels the previous track's pre-resolve and
        // any item-outcome wait (B3/B11): their results belong to the old
        // generation and must not install or resume anything.
        preresolveTask?.cancel()
        preresolveTask = nil
        preresolvedURL = nil
        if let continuation = pendingOutcomeContinuation {
            pendingOutcomeContinuation = nil
            pendingOutcomeGeneration = nil
            continuation.resume(returning: .superseded)
        }
        finishPlaybackReporting(completed: false)
        // A new track voids a seek aimed at the previous resolve (01-F09);
        // a seek made during *this* resolve is stored again by seek().
        pendingSeekPosition = nil
        // Silence the outgoing song now rather than when the next one is
        // ready: resolving its URL can take seconds, and meanwhile the old
        // item would keep playing under the new song's title and lyrics.
        if engine.currentItem != nil {
            engine.replaceCurrentItem(with: nil)
            releaseCurrentPlaybackResources()
        }
        currentTrack = track
        playbackAccountID = PlaybackSession.canonicalAccountID(AccountStore.shared.profile?.userId)
        progress = resumeAt
        // New song — push it to the lyric
        // outputs (the line follows when the cursor updates).
        syncLyricOutputs()
        duration = track.duration
        servedQuality = nil
        playingSourceName = nil
        isSwitchingAudioQuality = false
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        isTrial = false
        lyrics = nil
        isPlaying = true
        // B2: the URL is still resolving at this point — the transport and
        // mini player show a spinner until the resolve task below clears
        // this (a local file resolves in the same runloop, so no flash).
        isResolving = true
        lyricsCursor.activeIndex = nil
        lastLyricsCursorTime = 0
        // Before the URL is even resolved: holds the bars still rather than
        // letting them fall back to the decorative animation for the moment it
        // takes to find out whether this source can be tapped.
        AudioSpectrum.shared.beginPreparing()
        resolveGeneration += 1
        let generation = resolveGeneration
        if advancingAfterFailure {
            advancingAfterFailure = false
        } else {
            consecutiveFailures = 0
        }

        // The cache writes this track starts belong to the account playing
        // now: register it before the resolve task exists, so the loader
        // and prefetcher stamp their writes with this scope (03-F01).
        AudioCache.shared.setCurrentScope(accountScope: offlineAccountScope,
                                          provider: MusicProviderContext.shared.current.rawValue)
        // Nothing is sounding yet — the URL is still resolving — so the
        // lock screen must not claim playback until the asset is in.
        NowPlayingManager.shared.updateMetadata(for: track, duration: track.duration, playbackRate: 0)
        persistState()

        Task {
            await resolveAndLoad(track, generation: generation, localLease: localLease, resumeAt: resumeAt)
            // B2: the resolve is over for this generation — drop the
            // spinner. A superseding startPlaying already set the flag
            // for its own generation, so only clear when still current.
            if generation == resolveGeneration {
                isResolving = false
            }
        }
        Task {
            await loadLyrics(for: track, generation: generation)
        }
    }

    /// - Parameter skipsLocalCopies: set when the downloaded or cached copy
    ///   just failed to play, so the reload fetches the song again instead
    ///   of the same file.
    /// - Parameter officialFailed: set by the mid-stream retry: the track's
    ///   own platform already gave an address that died, so its branches
    ///   are skipped and the unlock chain runs instead.
    func resolveAndLoad(_ track: Track, generation: Int,
                                localLease: OfflinePlaybackLease? = nil,
                                skipsLocalCopies: Bool = false,
                                resumeAt: TimeInterval = 0,
                                officialFailed: Bool = false,
                                officialError: Error? = nil,
                                requiresActivePlayback: Bool = false) async {
        let quality = SettingsManager.shared.audioQuality.rawValue
        let cacheEnabled = SettingsManager.shared.enableAudioCache && !skipsLocalCopies
        // The best explanation of why the official chain failed, first
        // refusal wins: a QQ/vkey or platform refusal outranks the
        // NetEase fallback's, and a mid-stream death outranks both.
        var officialReason: String? = officialError.map(PlaybackFailure.describe)
        guard !requiresActivePlayback || isPlaying else { return }

        // A song imported on this device plays straight from its file: no
        // account, no network, no quality ladder, no unlock chain. This sits
        // ahead of the download lease so a local song never waits on it.
        if !skipsLocalCopies, let localURL = LocalMusicStore.shared.fileURL(for: track.id) {
            _ = await installResolvedAsset(AVURLAsset(url: localURL), for: track, generation: generation,
                                           durationMS: track.durationMS, resumeAt: resumeAt, isLocalFile: true)
            return
        }

        // A downloaded copy beats the network, and is all there is without one.
        if !skipsLocalCopies, let lease = await acquireOfflineLease(for: track, generation: generation, reusing: localLease) {
            await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
            return
        }
        guard generation == resolveGeneration else { return }

        if cacheEnabled {
            do {
                // A copy from a third-party source is not played ahead of
                // the service: it was cached when the service once refused
                // the song, often for a moment, and would otherwise stand in
                // for it from then on. It is still played below, once the
                // service refuses again.
                if let cached = try await AudioCache.shared.entry(
                    for: track.id,
                    requestedQuality: quality,
                    accountScope: offlineAccountScope,
                    provider: MusicProviderContext.shared.current.rawValue
                ) {
                    guard generation == resolveGeneration else { return }
                    let lease = await AudioCache.shared.retain(cached)
                    guard generation == resolveGeneration else {
                        releaseAudioCacheLease(lease)
                        return
                    }
                    servedQuality = cached.metadata.servedQuality
                    if case .unblock(let source) = cached.metadata.source {
                        playingSourceName = source
                    }
                    _ = await installResolvedAsset(
                        AVURLAsset(url: cached.fileURL),
                        for: track,
                        generation: generation,
                        durationMS: nil,
                        cacheLease: lease,
                        resumeAt: resumeAt
                    )
                    return
                }
            } catch {
                Self.resolveLog.error("Audio cache lookup failed: \(String(describing: error), privacy: .public)")
            }
        }

        // Without a network, the cache is the last place to look.
        if usesOfflineQueue {
            if cacheEnabled, await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt) { return }
            guard generation == resolveGeneration else { return }
            unavailableOffline(track, generation: generation)
            return
        }

        // B3: a URL pre-resolved while the previous song was ending —
        // install it instead of resolving again. Local files, leases and
        // the cache above already won; this only replaces the network
        // branches below. Never consumed on the official-failed retry:
        // the official stream is marked dead for this track there.
        if !officialFailed, let pre = takePreresolvedURL(for: track) {
            playingSourceName = pre.sourceName
            servedQuality = pre.servedQuality
            if pre.cacheable {
                _ = await loadResolvedURL(track, url: pre.url, durationMS: pre.durationMS,
                                          generation: generation, resumeAt: resumeAt)
            } else {
                _ = await installResolvedAsset(AVURLAsset(url: pre.url), for: track,
                                               generation: generation,
                                               durationMS: pre.durationMS,
                                               resumeAt: resumeAt)
            }
            return
        }

        // A QQ search result plays straight from QQ (vkey flow) — it has
        // no NetEase id to resolve, so the request below would be wasted.
        // If vkey refuses (a VIP-only song over anonymous auth), fall
        // through to the normal chain, which may still find the song on
        // another source.
        if !officialFailed, let qqMid = track.qqMid, !qqMid.isEmpty {
            do {
                let resolved = try await QQMusicAPI.shared.playback(songmid: qqMid, mediaMid: track.qqMediaMid,
                                                                    quality: ProviderAudioQuality(rawValue: quality) ?? .current)
                if let urlString = resolved.result?.url, let url = track.remotePlaybackURL(urlString) {
                    playingSourceName = String(localized: "QQ 音乐")
                    _ = await installResolvedAsset(AVURLAsset(url: url), for: track, generation: generation,
                                                   durationMS: track.durationMS > 0 ? track.durationMS : nil, resumeAt: resumeAt)
                    return
                }
                if let refusal = resolved.refusal, officialReason == nil {
                    officialReason = refusal.localizedDescription
                }
            } catch {
                if !(error is CancellationError), officialReason == nil {
                    officialReason = PlaybackFailure.describe(error)
                }
            }
        }

        // A KuGou / Qishui / Bodian track plays straight from its own
        // service, like the QQ branch above. Failure falls through to the
        // normal chain, which may still find the song on another source.
        // The catalog guard in song(id:) only opens for the track's own
        // platform: a song tapped while the base platform is another one
        // threw missingTrack here and never played — the playback twin
        // of item 9's detail-page class. Scope the lookup to the track's
        // own platform, the same route-by-owner rule item 9 used.
        if !officialFailed, let song = track.platformSong, song.source != .qq, song.source != .netease {
            do {
                let platform = MusicProvider(rawValue: song.source.rawValue) ?? .netease
                let urls = try await MusicProviderContext.scope(platform) {
                    try await PlatformMusicAPI.shared.songURLs(ids: [track.id], level: quality)
                }
                if let data = urls.first,
                   let urlString = data.url, !urlString.isEmpty, let url = track.remotePlaybackURL(urlString) {
                    playingSourceName = song.source.name
                    _ = await installResolvedAsset(AVURLAsset(url: url), for: track, generation: generation,
                                                   durationMS: track.durationMS > 0 ? track.durationMS : nil, resumeAt: resumeAt)
                    return
                }
            } catch {
                // A single-track refusal, thrown rather than swallowed:
                // keep it as the official reason for the toast.
                if !(error is CancellationError), officialReason == nil {
                    officialReason = PlaybackFailure.describe(error)
                }
            }
        }

        var data: SongURLData?
        do {
            // Strict per-platform isolation (B1): a foreign platform's id
            // must never reach the NetEase endpoint. QQ tracks already fell
            // through the vkey branch above and KuGou/Qishui/Bodian tracks
            // the `songURLs` branch; what is left for NetEase is a NetEase
            // track (or a legacy track with no platform handle at all).
            if !officialFailed, track.isNetEaseResolvable {
                // The requested tier, then standard — and when no tier
                // returns an address, the first refusal record, so the
                // caller can say why (its code/fee) rather than only that
                // playback failed.
                data = try await MusicAPI.preferredSongURL(ids: [track.id], level: quality)
            }
        } catch {
            guard generation == resolveGeneration else { return }
            if !(error is CancellationError) {
                if officialReason == nil { officialReason = PlaybackFailure.describe(error) }
                Self.resolveLog.error("Playback URL for \(track.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
            // A download covers a request that died on the network. Anything
            // else goes on below: a cached copy, then third-party sources.
            if ConnectivityFailure.matches(error) {
                if let lease = await acquireOfflineLease(for: track, generation: generation, anyQuality: true) {
                    await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
                    return
                }
                guard generation == resolveGeneration else { return }
                if usesOfflineQueue {
                    if cacheEnabled, await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt) { return }
                    guard generation == resolveGeneration else { return }
                    unavailableOffline(track, generation: generation)
                    return
                }
            }
        }
        guard generation == resolveGeneration else { return }

        // The service answered without an address: keep its code/fee so
        // the toast can say why, instead of only that playback failed.
        if let data, data.url?.isEmpty ?? true, officialReason == nil {
            officialReason = NeteaseRefusal.describe(code: data.code, fee: data.fee)
        }

        var resolvedURL: URL?
        if let urlString = data?.url {
            resolvedURL = track.remotePlaybackURL(urlString)
        }

        // The service refused, or offers only a trial: a copy already cached,
        // of the service's own at another quality or of a third-party source,
        // plays before third-party sources are asked again. Trials are never
        // cached, so a cached copy of a trial song is the whole song.
        if resolvedURL == nil || data?.freeTrialInfo != nil, cacheEnabled,
           await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt) {
            return
        }
        guard generation == resolveGeneration else { return }

        guard generation == resolveGeneration else { return }

        // The cache was already searched above, before third-party sources.
        guard let url = resolvedURL else {
            // Nothing anywhere could play: fold the official reason into
            // the running failure account and show the multi-line toast.
            let official = officialReason
                ?? (data?.freeTrialInfo != nil ? String(localized: "仅提供试听片段") : nil)
                ?? track.playability(privilege: nil,
                                    isLoggedIn: AccountStore.shared.isLoggedIn,
                                    vipType: AccountStore.shared.vipType).reason
                ?? (track.platformSong == nil
                    ? NeteaseRefusal.describe(code: data?.code, fee: data?.fee ?? 0)
                    : String(localized: "没有返回播放地址"))
            noteFailure(for: track, official: official)
            handleUnplayable()
            return
        }

        servedQuality = Self.measuredQuality(data: data)?.rawValue ?? data?.level
        if data?.freeTrialInfo != nil {
            isTrial = true
            ToastCenter.shared.show(String(localized: "当前为试听片段"))
        }
        _ = await loadResolvedURL(track, url: url, durationMS: data?.time, generation: generation, resumeAt: resumeAt)
    }

    /// Records a failure into the running account for this track,
    /// creating it on first use. The official reason takes the newest
    /// value; each source keeps its first reason.
    func noteFailure(for track: Track, official: String? = nil) {
        var failure = playbackFailure ?? PlaybackFailure(platform: PlaybackFailure.platformName(for: track), official: nil)
        failure.merge(official: official)
        playbackFailure = failure
    }

    /// Mid-stream failure, second time around: the official stream is
    /// dead and the reload already failed once. A connection failure
    /// tries an offline copy first; otherwise the whole chain runs again
    /// with the official stream marked failed (its branches skipped).
    /// Still nothing: `resolveAndLoad` ends in the toast.
    func openAnotherSource(track: Track, generation: Int, error: Error?,
                                   requiresActivePlayback: Bool, resumeAt: TimeInterval) {
        guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
        // Defensive twin of the handleItemFailure intercept: a local file
        // must never re-enter the platform resolve chain, whichever caller
        // routes it here.
        if LocalMusicStore.shared.isLocal(track.id) {
            playbackFailure = PlaybackFailure(platform: "", official: String(localized: "本地文件无法播放或已被删除"))
            handleUnplayable()
            return
        }
        if let error, ConnectivityFailure.matches(error) {
            noteFailure(for: track, official: PlaybackFailure.describe(error))
            handleConnectivityItemFailure(track: track, generation: generation)
            return
        }
        Task {
            await resolveAndLoad(track, generation: generation, skipsLocalCopies: true,
                                resumeAt: resumeAt, officialFailed: true,
                                officialError: error, requiresActivePlayback: requiresActivePlayback)
        }
    }

    func handleUnplayable() {
        consecutiveFailures += 1
        // 05-F11: in FM mode the failure belongs on the car screen, not
        // in the driver's pocket — publish it for the CarPlay FM tab
        // (phone toast only when CarPlay is not connected). Outside FM
        // mode the toast is unchanged.
        let message: String
        if let track = currentTrack, let failure = playbackFailure, !failure.lines.isEmpty {
            message = failure.message(for: track)
        } else if let track = currentTrack {
            message = String(localized: "《\(track.name)》无法播放：没有返回播放地址")
        } else {
            message = String(localized: "没有返回播放地址")
        }
        if isFMMode { reportFMFailure(message) } else { ToastCenter.shared.show(message) }
        guard isPlaying else {
            engine.replaceCurrentItem(with: nil)
            releaseCurrentPlaybackResources()
            // Stopped: the lock screen and the disk must agree that
            // nothing is playing (05-F3).
            NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            persistState()
            return
        }
        if consecutiveFailures < 5 {
            advancingAfterFailure = true
            advanceToNext(userInitiated: false)
        } else {
            isPlaying = false
            NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            persistState()
        }
    }

    /// 智能音质选择：the tier the URL's real bitrate
    /// measures, or nil when it cannot be told. `SongURLData.br` is the
    /// URL's actual bitrate; `level` is only the tier that was asked
    /// for — a "Hi-Res" label on a 128k URL must not reach the badge.
    /// FLAC is never tiered from `br` (700–1400k for lossless and
    /// Hi-Res alike), and an unknown type above 320k is left alone —
    /// probably lossless with an unlabelled type. Gated by the
    /// `smartQualityMeasured` setting (default on); off restores the
    /// old label behaviour. Used by the official resolve path and the
    /// preresolver so both agree.
    static func measuredQuality(data: SongURLData?) -> AudioQuality? {
        guard SettingsManager.shared.smartQualityMeasured,
              let data, data.br > 0 else { return nil }
        let type = data.type?.lowercased() ?? ""
        guard type != "flac" else { return nil }
        if data.br > 320_000, !["mp3", "m4a", "aac"].contains(type) { return nil }
        return AudioQualityCheck.lossyTier(bitrate: Double(data.br))
    }

}
#endif

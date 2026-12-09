#if os(iOS)
import Foundation

/// A manual source choice for the playing song: one of the track's
/// own platform's tiers. Only official tiers are offered.
enum PlaybackSourceChoice: Equatable {
    case official(AudioQuality)
}

@MainActor
extension PlayerService {

    /// Switches the playing song to another official tier, in place,
    /// from the current position. Bumps the resolve generation so an
    /// in-flight resolve for the old choice can never install after
    /// this one. Returns true only when the new stream opened.
    func switchSource(to choice: PlaybackSourceChoice) async -> Bool {
        guard let track = currentTrack else { return false }
        resolveGeneration += 1
        let generation = resolveGeneration
        isSwitchingAudioQuality = true
        defer {
            // A newer switch may already be running: only the latest
            // one clears the flag.
            if resolveGeneration == generation { isSwitchingAudioQuality = false }
        }
        let position = PlaybackPlatforms.clampedResumePosition(
            currentPosition: livePlaybackTime, currentDuration: duration, newDuration: track.duration)

        switch choice {
        case .official(let quality):
            guard let stream = await Self.officialStreamURL(track: track, quality: quality) else {
                ToastCenter.shared.show(String(localized: "官方音源暂无此音质"))
                return false
            }
            playingSourceName = nil
            servedQuality = stream.servedQuality?.rawValue ?? quality.rawValue
            isTrial = false
            let result = await loadResolvedURL(track, url: stream.url,
                                               durationMS: track.durationMS > 0 ? track.durationMS : nil,
                                               generation: generation, resumeAt: position,
                                               awaitsOpenOutcome: true)
            switch result {
            case .loaded:
                ToastCenter.shared.show(String(localized: "已切换到官方音源"))
                return true
            case .superseded:
                return false
            case .failed:
                servedQuality = nil
                ToastCenter.shared.show(String(localized: "切换失败"))
                return false
            }
        }
    }

    /// The track's own platform's stream at exactly one tier (Phase 7,
    /// N15): no fallback to standard, no trial-only tiers. Mirrors the
    /// official branches of the resolve chain, so the picker offers
    /// exactly the tiers the player itself would serve. Returns the
    /// stream and the tier the server actually returned for it.
    static func officialStreamURL(track: Track, quality: AudioQuality) async -> (url: URL, servedQuality: AudioQuality?)? {
        // QQ: the vkey flow, straight from the songmid. A refusal
        // (VIP-only over anonymous auth) is nil, not an error — the
        // picker simply does not offer the tier.
        if let qqMid = track.qqMid, !qqMid.isEmpty {
            do {
                let resolved = try await QQMusicAPI.shared.playback(
                    songmid: qqMid, mediaMid: track.qqMediaMid,
                    quality: ProviderAudioQuality(rawValue: quality.rawValue) ?? .current)
                if let urlString = resolved.result?.url,
                   let url = track.remotePlaybackURL(urlString) {
                    return (url, resolved.result?.quality)
                }
            } catch {
                if error is CancellationError { return nil }
            }
            return nil
        }
        // KuGou / Qishui / Bodian: the platform's own endpoint.
        // Same route-by-owner scope as resolveAndLoad: the catalog
        // guard only opens for the track's own platform.
        if let song = track.platformSong, song.source != .qq, song.source != .netease {
            do {
                let platform = MusicProvider(rawValue: song.source.rawValue) ?? .netease
                let urls = try await MusicProviderContext.scope(platform) {
                    try await PlatformMusicAPI.shared.songURLs(ids: [track.id], level: quality.rawValue)
                }
                if let data = urls.first,
                   data.freeTrialInfo == nil,
                   let urlString = data.url, !urlString.isEmpty,
                   let url = track.remotePlaybackURL(urlString) {
                    return (url, data.level.flatMap(AudioQuality.init(rawValue:)) ?? quality)
                }
            } catch {
                if error is CancellationError { return nil }
            }
            return nil
        }
        // NetEase (or a legacy track with no platform handle): the
        // per-tier request, never the standard-falling-back one.
        guard track.isNetEaseResolvable else { return nil }
        do {
            guard let data = try await MusicAPI.songURLRetrying(ids: [track.id], level: quality.rawValue).first,
                  data.freeTrialInfo == nil,
                  let urlString = data.url, !urlString.isEmpty,
                  let url = track.remotePlaybackURL(urlString) else { return nil }
            return (url, data.level.flatMap(AudioQuality.init(rawValue:)) ?? quality)
        } catch {
            return nil
        }
    }
}
#endif

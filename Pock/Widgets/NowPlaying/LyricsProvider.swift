//
//  LyricsProvider.swift
//  Pock
//
//  Created by Julien on 29/11/2026.
//  Copyright © 2026 Pierluigi Galdi. All rights reserved.
//

import Foundation
import AppKit
import Defaults

/**
 Fetches time-synced lyrics for the current track from lrclib.net (free, no
 account). Apple's AppleScript only exposes plain-text lyrics, which are never
 synchronized: those are ignored on purpose — the lyrics band only ever shows
 lyrics that carry per-line timestamps (LRC format).

 Fetch strategy: the exact `/api/get` endpoint first (artist + track + album +
 duration), which returns the canonical record for the playing version; the
 search endpoint acts as fallback. Candidates whose duration drifts from the
 playing track's duration are penalized, which keeps covers and remixes out.
*/
final class LyricsProvider {

    /// Shared instance
    static let shared: LyricsProvider = LyricsProvider()

    /// Posted on both `NotificationCenter.default` and the workspace center when
    /// a fetch for the given track finished (see the `didUpdateKey*` keys).
    static let lyricsDidUpdate = Notification.Name(rawValue: "pockLyricsDidUpdate")
    static let didUpdateKeyTitle      = "title"
    static let didUpdateKeyArtist     = "artist"
    static let didUpdateKeyHasSynced  = "hasSynced"

    /// One line of LRC lyrics.
    struct LRCLine {
        let time: Double   /// seconds from the start of the track
        let text: String
    }

    /// Parsed, sorted lyrics for one track.
    final class LyricsTrack {
        let lines: [LRCLine]
        init(lines: [LRCLine]) {
            self.lines = lines
        }
    }

    /// Availability for the given track: loading means a fetch is in flight.
    enum Availability {
        case loading
        case ready(LyricsTrack)
        case none
    }

    /// Cache box: track = lyrics, nil = fetched but no synchronized lyrics found.
    private final class Box {
        let track: LyricsTrack?
        let fetchedAt: Date = Date()
        init(_ track: LyricsTrack?) {
            self.track = track
        }
    }

    /// Core
    private let cache = NSCache<NSString, Box>()
    private var inFlight: [String] = []
    private let negativeCacheTTL: TimeInterval = 600.0
    private let baseURL = "https://lrclib.net"

    private init() {
        cache.countLimit = 300
    }

    /// Cache key for a track (nil when the track is unusable for lyrics).
    private func cacheKey(for title: String?, artist: String?) -> String? {
        guard let title = title, !title.isEmpty,
              let artist = artist, !artist.isEmpty else {
            return nil
        }
        return "\(artist)|\(title)"
    }

    /// Current availability, starting a fetch when possible.
    func availability(for title: String?, artist: String?, album: String? = nil) -> Availability {
        guard let key = cacheKey(for: title, artist: artist) else {
            return .none
        }
        let k = key as NSString
        if let box = cache.object(forKey: k) {
            if let track = box.track {
                return .ready(track)
            }
            if Date().timeIntervalSince(box.fetchedAt) > negativeCacheTTL {
                cache.removeObject(forKey: k)
                return fetch(for: title, artist: artist, album: album, key: key)
            }
            return .none
        }
        return fetch(for: title, artist: artist, album: album, key: key)
    }

    /// Starts the network fetch for the given track if none is in flight.
    @discardableResult
    private func fetch(for title: String?, artist: String?, album: String?, key: String) -> Availability {
        guard let title = title, let artist = artist else {
            return .none
        }
        guard !inFlight.contains(key) else {
            return .loading
        }
        inFlight.append(key)

        func encode(_ value: String) -> String {
            return value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        }

        /// 1. Exact match (canonical record for the playing version).
        /// 2. Search fallback.
        let trackDuration = Int(NowPlayingHelper.shared.playheadSample.duration.rounded())
        var urls: [URL] = []
        if let album = album, !album.isEmpty, trackDuration > 0,
           let exact = URL(string: "\(baseURL)/api/get?artist_name=\(encode(artist))&track_name=\(encode(title))&album_name=\(encode(album))&duration=\(trackDuration)") {
            urls.append(exact)
        }
        if let search = URL(string: "\(baseURL)/api/search?artist_name=\(encode(artist))&track_name=\(encode(title))") {
            urls.append(search)
        }
        guard !urls.isEmpty else {
            inFlight.removeAll { $0 == key }
            return .none
        }

        continueChain(urls, from: 0) { [weak self] data in
            DispatchQueue.main.async {
                self?.finishFetch(for: title, artist: artist, key: key, data: data)
            }
        }
        return .loading
    }

    /// Tries the URLs in order, passing the first 200 response's data through.
    private func continueChain(_ urls: [URL], from index: Int, completion: @escaping (Data?) -> Void) {
        guard index < urls.count else {
            completion(nil)
            return
        }
        var request = URLRequest(url: urls[index], timeoutInterval: 15.0)
        request.setValue("PockV3/3.1 (+https://github.com/QuadLife/PockV3)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { (data, response, _) in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let data = data {
                completion(data)
                return
            }
            self.continueChain(urls, from: index + 1, completion: completion)
        }.resume()
    }

    /// Parses the fetch result, caches it and notifies the widgets.
    private func finishFetch(for title: String, artist: String, key: String, data: Data?) {
        inFlight.removeAll { $0 == key }
        let k = key as NSString
        var track: LyricsTrack? = nil

        if let data = data, let results = LyricsProvider.parseResults(from: data) {
            track = pickBestResult(from: results, title: title, artist: artist)
        }
        cache.setObject(Box(track), forKey: k)

        let userInfo: [String: Any] = [
            LyricsProvider.didUpdateKeyTitle: title,
            LyricsProvider.didUpdateKeyArtist: artist,
            LyricsProvider.didUpdateKeyHasSynced: track != nil
        ]
        NotificationCenter.default.post(name: LyricsProvider.lyricsDidUpdate, object: nil, userInfo: userInfo)
        NSWorkspace.shared.notificationCenter.post(name: LyricsProvider.lyricsDidUpdate, object: nil, userInfo: userInfo)
    }

    /// `/api/get` answers a single object, `/api/search` an array: normalize.
    static func parseResults(from data: Data) -> [[String: Any]]? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return nil
        }
        if let array = json as? [[String: Any]] {
            return array
        }
        if let single = json as? [String: Any] {
            return [single]
        }
        return nil
    }

    /// Picks the best `syncedLyrics` entry: duration closest to the playing
    /// track's duration, penalized when the result's name drifts from the query
    /// (keeps covers, remixes and live versions out).
    private func pickBestResult(from results: [[String: Any]], title: String, artist: String) -> LyricsTrack? {
        let trackDuration = NowPlayingHelper.shared.playheadSample.duration
        let requestedTitle  = title.lowercased()
        let requestedArtist = artist.lowercased()
        var best: LyricsTrack? = nil
        var bestScore: Double = .greatestFiniteMagnitude

        for result in results {
            guard result["instrumental"] as? Bool != true,
                  let synced = result["syncedLyrics"] as? String,
                  !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let parsed = LyricsProvider.parseLRC(synced),
                  parsed.count > 0 else {
                continue
            }
            var score: Double = 0
            let resultDuration = result["duration"] as? Double ?? 0
            if trackDuration > 0 && resultDuration > 0 {
                let delta = abs(resultDuration - trackDuration)
                score += delta
                if delta > 6.0 {
                    score += 500.0
                }
            }
            let candidateTitle  = (result["trackName"]  as? String ?? "").lowercased()
            let candidateArtist = (result["artistName"] as? String ?? "").lowercased()
            if !candidateTitle.contains(requestedTitle) {
                score += 250.0
            }
            if !candidateArtist.contains(requestedArtist) {
                score += 100.0
            }
            let candidate = LyricsTrack(lines: parsed)
            if score < bestScore {
                bestScore = score
                best = candidate
            }
        }
        return best
    }

    /// Parses LRC content: `[mm:ss.xx]` (one or several tags per line).
    static func parseLRC(_ content: String) -> [LRCLine]? {
        guard let regex = try? NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[.,](\\d{1,3}))?\\]", options: []) else {
            return nil
        }
        var result: [LRCLine] = []
        for rawLine in content.components(separatedBy: CharacterSet.newlines) {
            guard !rawLine.isEmpty else { continue }
            let range = NSRange(location: 0, length: (rawLine as NSString).length)
            let matches = regex.matches(in: rawLine, options: [], range: range)
            guard let lastMatch = matches.last else { continue }

            let text = (rawLine as NSString)
                .substring(from: lastMatch.range.location + lastMatch.range.length)
                .trimmingCharacters(in: .whitespaces)
            for match in matches {
                let minutes = Double((rawLine as NSString).substring(with: match.range(at: 1))) ?? 0
                let seconds = Double((rawLine as NSString).substring(with: match.range(at: 2))) ?? 0
                let fracString = match.range(at: 3).location != NSNotFound
                    ? (rawLine as NSString).substring(with: match.range(at: 3))
                    : ""
                let frac = fracString.isEmpty ? 0.0 : (Double(fracString) ?? 0.0)
                let time = minutes * 60.0 + seconds + frac / pow(10.0, Double(fracString.count))
                result.append(LRCLine(time: time, text: text))
            }
        }
        result.sort { $0.time < $1.time }
        return result.count > 0 ? result : nil
    }
}

/// Shared runtime state of the lyrics band (read by the band widget and the
/// main controller; maintained by `NowPlayingView`).
enum LyricsBand {
    /// Whether the band is currently visible (enabled + available lyrics).
    static var isActive: Bool = false

    /// The scrolling band view (registered by its widget); the main controller
    /// pins an explicit width on it — flexible sizing paints wrong on macOS 27.
    weak static var bandView: LyricsBandView?

    /// Lines currently displayed and their paused state, as computed by
    /// `NowPlayingView` — applied by the band widget on every `didChange`.
    static var lines: [LyricsProvider.LRCLine] = []
    static var isPaused: Bool = false

    /// Posted on both notification centers whenever the visibility changes.
    static let didChange = Notification.Name(rawValue: "pockLyricsBandDidChange")
    static let activeUserInfoKey = "active"
}

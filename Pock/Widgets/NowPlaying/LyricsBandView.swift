//
//  LyricsBandView.swift
//  Pock
//
//  Created by Julien on 29/11/2026.
//  Copyright © 2026 Pierluigi Galdi. All rights reserved.
//

import Foundation
import AppKit
import Defaults

/**
 Time-synced lyrics scrolling band.

 Lines are laid left to right in track order; the horizontal offset is derived
 from the playback position so the whole band glides continuously — the line
 being sung is centered, the previous line sits at its left and upcoming lines
 arrive from the right. Faster passages simply carry their own timestamps, so
 the scroll speed follows the song, like the Music app.
*/
final class LyricsBandView: NSView {

    /// Core
    private var entries: [LyricsProvider.LRCLine] = []
    private var lefts:   [CGFloat] = []
    private var centers: [CGFloat] = []
    private var isPaused: Bool = false
    private var timer: Timer?
    private var measuredWidth: CGFloat = -1.0

    /// UI — a slightly larger font carries better on the strip.
    private let lineFont   = NSFont.systemFont(ofSize: 13.5)
    private let lineBold   = NSFont.systemFont(ofSize: 13.5, weight: .medium)
    private let lineGap:   CGFloat = 26.0
    private let edgeFade:  CGFloat = 14.0
    private let fadeInset: CGFloat = 8.0

    /// Lines for the current track (nil = nothing to show).
    func setLines(_ lines: [LyricsProvider.LRCLine]?) {
        let newEntries = lines ?? []
        let changed = newEntries.map({ "\($0.time)|\($0.text)" }) != entries.map({ "\($0.time)|\($0.text)" })
        guard changed else {
            if timer == nil && !newEntries.isEmpty && !isHidden { startTimer() }
            return
        }
        entries = newEntries
        measure()
        needsDisplay = true
        if !newEntries.isEmpty && !isHidden {
            startTimer()
        }else {
            stopTimer()
        }
    }

    /// Paused playback freezes the scroll and dims the band.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        guard window != nil else { stopTimer(); return }
        if !entries.isEmpty && !isHidden { startTimer() }
    }

    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { stopTimer() } else { startTimer() }
        }
    }

    override func layout() {
        super.layout()
        measure()
        needsDisplay = true
    }

    // MARK: - Layout

    private func measure() {
        lefts.removeAll()
        centers.removeAll()
        let attributes: [NSAttributedString.Key: Any] = [.font: lineFont]
        let maxWidth = bounds.width - fadeInset * 2.0
        var x: CGFloat = 0.0
        for entry in entries {
            var width = (entry.text as NSString).size(withAttributes: attributes).width
            var text = entry.text
            if maxWidth > 0, width > maxWidth {
                text = entry.text
                while text.count > 1 && (text as NSString).size(withAttributes: attributes).width > maxWidth - 8 {
                    text = String(text.dropLast())
                }
                text = text + "…"
                width = (text as NSString).size(withAttributes: attributes).width
            }
            lefts.append(x)
            centers.append(x + width / 2.0)
            x += width + lineGap
        }
    }

    // MARK: - Scrolling

    /// The playback position this view follows (interpolated between polls).
    private var playhead: Double {
        return NowPlayingHelper.shared.currentPlayhead()
    }

    /// Horizontal origin for the line centers in view coordinates.
    private func contentOriginX(at playhead: Double) -> CGFloat? {
        guard !entries.isEmpty, !centers.isEmpty else { return nil }
        var current = 0
        for (index, entry) in entries.enumerated() {
            if entry.time <= playhead { current = index } else { break }
        }
        let base = centers[current]
        let next = current + 1 < entries.count ? centers[current + 1] : nil
        guard let next = next, entries[current + 1].time > entries[current].time else {
            return base
        }
        /// The line being sung stays centered through most of its singing
        /// window; the scroll then glides smoothly (never snapping) toward the
        /// next line over the last 20%.
        let duration = entries[current + 1].time - entries[current].time
        let holdDuration = duration * 0.8
        let elapsed = playhead - entries[current].time
        var progress: Double = 0.0
        if elapsed > holdDuration {
            let tail = min(1.0, (elapsed - holdDuration) / max(0.001, duration - holdDuration))
            progress = tail * tail * (3.0 - 2.0 * tail)   /// smoothstep easing
        }
        return base + CGFloat(progress) * (next - base)
    }

    // MARK: - Timer

    private func startTimer() {
        guard timer == nil, !entries.isEmpty, !isHidden else { return }
        let newTimer = Timer(timeInterval: 1.0 / 45.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick() {
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        /// The band's width settles after the bar lays out (and flips between
        /// options A and B): re-measure the content whenever it changes —
        /// never rely on `layout()` timing alone. TEMPORARY diagnostics line.
        if bounds.width != measuredWidth {
            measuredWidth = bounds.width
            measure()
        }
        NSColor(calibratedWhite: 0.0, alpha: 1.0).setFill()
        dirtyRect.fill()
        guard !entries.isEmpty, let originX = contentOriginX(at: self.playhead) else { return }

        let playheadValue = self.playhead
        var currentIndex = 0
        for (index, entry) in entries.enumerated() {
            if entry.time <= playheadValue { currentIndex = index } else { break }
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: lineFont]
        let boldAttributes: [NSAttributedString.Key: Any] = [.font: lineBold]
        let midY = bounds.height / 2.0
        let alphaScale: CGFloat = isPaused ? 0.45 : 1.0

        /// The content point that must sit at the center of the band.
        let viewOrigin = bounds.width / 2.0 - originX

        NSGraphicsContext.current?.saveGraphicsState()
        dirtyRect.clip()
        for (index, entry) in entries.enumerated() {
            guard !entry.text.isEmpty else { continue }
            let viewX = viewOrigin + lefts[index]
            guard viewX < bounds.width + 2.0, viewX + 400.0 > 2.0 else { continue }
            let isCurrent = index == currentIndex
            let textWidth = (entry.text as NSString).size(withAttributes: isCurrent ? boldAttributes : attributes).width
            guard viewX + textWidth > -2.0, viewX < bounds.width + 2.0 else { continue }
            let textColor: NSColor
            if isCurrent {
                textColor = NSColor(calibratedWhite: 1.0, alpha: 1.0 * alphaScale)
            }else if abs(index - currentIndex) == 1 {
                textColor = NSColor(calibratedWhite: 1.0, alpha: 0.55 * alphaScale)
            }else {
                textColor = NSColor(calibratedWhite: 1.0, alpha: 0.30 * alphaScale)
            }
            let font = isCurrent ? lineBold : lineFont
            let lineHeight = (entry.text as NSString).size(withAttributes: [.font: font]).height
            (entry.text as NSString).draw(
                at: NSPoint(x: viewX, y: midY - lineHeight / 2.0),
                withAttributes: [.font: font, .foregroundColor: textColor]
            )
        }
        NSGraphicsContext.current?.restoreGraphicsState()

        /// Edge fading: black gradients painted over the clipped text at both ends.
        let fadeGradient = NSGradient(
            colors: [NSColor(calibratedWhite: 0.0, alpha: 1.0), NSColor(calibratedWhite: 0.0, alpha: 0.0)]
        )
        fadeGradient?.draw(in: NSRect(x: 0.0, y: 0.0, width: edgeFade, height: bounds.height), angle: 270.0)
        fadeGradient?.draw(in: NSRect(x: bounds.width - edgeFade, y: 0.0, width: edgeFade, height: bounds.height), angle: 90.0)
    }
}

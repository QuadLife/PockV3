//
//  LyricsBandWidget.swift
//  Pock
//
//  Created by Julien on 29/11/2026.
//  Copyright © 2026 Pierluigi Galdi. All rights reserved.
//

import Foundation
import PockKit
import Defaults

/**
 The scrolling lyrics band as its own Touch Bar widget — the same pattern as
 the Dock: a flexible middle item that absorbs the space between the fixed Now
 Playing area and the right side of the bar (Option A keeps the bar's right
 end, Option B leaves the room the Status block needs).

 The A/B layout toggle sits at the right end of the band item, so it exists
 only while the band is on the bar (i.e. while lyrics are scrolling).
*/
class LyricsBandWidget: PKWidget {

    var identifier: NSTouchBarItem.Identifier = NSTouchBarItem.Identifier.lyricsBand
    var customizationLabel: String            = "Lyrics".localized
    var view: NSView!

    /// UI
    private var bandView: LyricsBandView!
    private var layoutButton: NSButton!

    required init() {
        let stack = NSStackView(frame: .zero)
        stack.orientation  = .horizontal
        stack.alignment    = .centerY
        stack.distribution = .fill
        stack.spacing      = 4

        /// The band view is a long-lived single instance (registered at app
        /// start by `PockMainController`) — reusing it sidesteps re-layouts
        /// of the touch bar's item adoption between recreations.
        let band = LyricsBand.bandView ?? LyricsBandView(frame: NSRect(x: 0, y: 0, width: 80, height: 30))
        band.setContentHuggingPriority(.init(1), for: .horizontal)
        band.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        band.snp.makeConstraints({ m in
            m.height.equalTo(30)
        })
        band.isHidden = true
        bandView = band
        LyricsBand.bandView = band

        layoutButton = NSButton(image: LyricsIcons.layoutToggleIcon(), target: self, action: #selector(toggleLayout))
        layoutButton.bezelColor = .black
        layoutButton.snp.makeConstraints({ m in
            m.width.equalTo(26)
        })

        stack.addArrangedSubview(bandView)
        stack.addArrangedSubview(layoutButton)
        view = stack

        self.applyLyricsBandState()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(lyricsBandStateChanged(_:)),
                                               name: LyricsBand.didChange,
                                               object: nil)
    }

    deinit {
        LyricsBand.bandView = nil
        NotificationCenter.default.removeObserver(self)
    }

    func viewDidAppear() {
        self.applyLyricsBandState()
    }

    /// Applies the shared lyrics state (kept by `NowPlayingView`).
    @objc private func lyricsBandStateChanged(_ notification: Notification) {
        self.applyLyricsBandState()
    }

    private func applyLyricsBandState() {
        bandView.isHidden  = !LyricsBand.isActive
        bandView.setLines(LyricsBand.lines)
        bandView.setPaused(LyricsBand.isPaused)
    }

    /// Flip Option A (band covers the whole bar) / Option B (Status kept).
    @objc private func toggleLayout() {
        Defaults[.lyricsBandKeepStatus].toggle()
        let userInfo: [String: Bool] = [LyricsBand.activeUserInfoKey: LyricsBand.isActive]
        NotificationCenter.default.post(name: LyricsBand.didChange, object: nil, userInfo: userInfo)
        NSWorkspace.shared.notificationCenter.post(name: LyricsBand.didChange, object: nil, userInfo: userInfo)
    }

}

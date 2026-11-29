//
//  NowPlayingWidget.swift
//  Pock
//
//  Created by Pierluigi Galdi on 17/02/2019.
//  Copyright © 2019 Pierluigi Galdi. All rights reserved.
//

import Foundation
import PockKit
import Defaults

class NowPlayingWidget: PKWidget {
    
    var identifier: NSTouchBarItem.Identifier = NSTouchBarItem.Identifier.nowPlaying
    var customizationLabel: String            = "Now Playing".localized
    var view: NSView!
    
    /// UI
    private var nowPlayingView: NowPlayingView = NowPlayingView(frame: .zero)
    
    required init() {
        self.updateNowPLayingItemView()
        self.registerForNotifications()
        self.view = nowPlayingView
    }
    
    private func registerForNotifications() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(updateNowPLayingItemView),
                                               name: NowPlayingHelper.kNowPlayingItemDidChange,
                                               object: nil
        )
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(lyricsDidUpdateNotification),
                                               name: LyricsProvider.lyricsDidUpdate,
                                               object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(self,
                                               selector: #selector(updateNowPlayingStyle),
                                               name: .didChangeNowPlayingWidgetStyle,
                                               object: nil
        )
    }

    @objc private func updateNowPLayingItemView() {
        nowPlayingView.item = NowPlayingHelper.shared.nowPlayingItem
    }

    /// A lyrics fetch finished for the current track: re-evaluate the band.
    @objc private func lyricsDidUpdateNotification() {
        nowPlayingView.updateLyricsBand()
    }
    
    @objc private func updateNowPlayingStyle() {
        nowPlayingView.style = Defaults[.nowPlayingWidgetStyle]
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
}

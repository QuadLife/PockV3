//
//  NowPlayingView.swift
//  Pock
//
//  Created by Pierluigi Galdi on 14/12/2019.
//  Copyright © 2019 Pierluigi Galdi. All rights reserved.
//

import Foundation
import Defaults

fileprivate let playIconName  = NSImage.touchBarPlayTemplateName
fileprivate let pauseIconName = NSImage.touchBarPauseTemplateName
fileprivate let previousIcon = NSImage(named: NSImage.touchBarRewindTemplateName)!
fileprivate let nextIcon     = NSImage(named: NSImage.touchBarFastForwardTemplateName)!

class NowPlayingView: PKView {

    /// UI
    private let stackView: NSStackView = NSStackView(frame: .zero)

    /// Lyrics band UI
    private var lyricsButton: NSButton!
    private var wasActive: Bool = false

    /// Contents UI
    private var itemView:        NowPlayingItemView?
    private var playPauseButton: NSButton?
    private var previousButton:  NSButton {
        let button = NSButton(image: previousIcon, target: self, action: #selector(skipToPreviousItem))
        button.bezelColor = .black
        button.snp.makeConstraints({ m in
            m.width.equalTo(32)
        })
        return button
    }
    private var nextButton: NSButton {
        let button = NSButton(image: nextIcon, target: self, action: #selector(skipToNextItem))
        button.bezelColor = .black
        button.snp.makeConstraints({ m in
            m.width.equalTo(32)
        })
        return button
    }
    
    /// Core
    private var shouldHideWidget: Bool {
        if Defaults[.hideNowPlayingIfNoMedia] {
            return item?.appBundleIdentifier == nil
        }
        return false
    }
    
    /// Styles
    public var style: NowPlayingWidgetStyle = Defaults[.nowPlayingWidgetStyle] {
        didSet {
            configureUIElements()
        }
    }
    
    /// Data
    public var item: NowPlayingItem? = nil {
        didSet {
            self.updateContentViews()
        }
    }
    
    /// Overrides
    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: 30))
        self.configureStackView()
        self.configureLyricsElements()
        self.configureUIElements()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.configureStackView()
        self.configureLyricsElements()
        self.configureUIElements()
    }

    /// Configuration
    private func configureStackView() {
        stackView.alignment = .centerY
        stackView.distribution = .fill
        stackView.spacing = 6
        addSubview(stackView)
        stackView.snp.makeConstraints({ m in
            m.left.top.right.bottom.equalToSuperview()
        })
    }

    /// The lyrics toggle button (far left). The scrolling band lives in its
    /// own Touch Bar widget (see `LyricsBandWidget`).
    private func configureLyricsElements() {
        lyricsButton = NSButton(image: LyricsIcons.lyricsIcon(active: false), target: self, action: #selector(toggleLyricsBand))
        lyricsButton.bezelColor    = .black
        lyricsButton.wantsLayer    = true
        lyricsButton.snp.makeConstraints({ m in
            m.width.equalTo(32)
        })
    }

    private func configureUIElements() {
        removeArrangedSubviews()
        switch style {
        case .default, .onlyInfo:
            guard itemView == nil else { break }
            itemView = NowPlayingItemView(frame: .zero, leftToRight: true)
            itemView?.nowPLayingItem = item
            setupGestureHandlers()
        case .playPause:
            guard playPauseButton == nil else { break }
            let icon = NSImage(named: item?.isPlaying ?? false ? pauseIconName : playIconName)!
            playPauseButton = NSButton(image: icon, target: self, action: #selector(togglePlayPause))
            playPauseButton?.bezelColor = .black
            playPauseButton?.snp.makeConstraints({ m in
                m.width.equalTo(32)
            })
        }
        addArrangedSubviews()
    }
    
    private func removeArrangedSubviews() {
        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        playPauseButton = nil
        itemView        = nil
    }

    private func addArrangedSubviews() {
        guard !shouldHideWidget else {
            return
        }
        var views: [NSView] = [lyricsButton]
        switch style {
        case .default:
            views.append(contentsOf: [previousButton, itemView!, nextButton])
        case .onlyInfo:
            views.append(contentsOf: [itemView!])
        case .playPause:
            views.append(contentsOf: [previousButton, playPauseButton!, nextButton])
        }
        for view in views {
            stackView.addArrangedSubview(view)
        }
        self.updateLyricsBand()
    }
    
    private func setupGestureHandlers() {
        switch self.style {
        case .playPause:
            itemView?.didTap        = nil
            itemView?.didSwipeLeft  = nil
            itemView?.didSwipeRight = nil
        case .default, .onlyInfo:
            itemView?.didTap        = { [unowned self] in self.togglePlayPause()    }
            itemView?.didSwipeLeft  = { [unowned self] in self.skipToPreviousItem() }
            itemView?.didSwipeRight = { [unowned self] in self.skipToNextItem()     }
        }
    }
    
    /// Update
    private func updateContentViews() {
        guard !shouldHideWidget else {
            removeArrangedSubviews()
            self.updateLyricsBand()
            return
        }
        if stackView.arrangedSubviews.isEmpty {
            configureUIElements()
        }
        switch style {
        case .default, .onlyInfo:
            itemView?.nowPLayingItem = item
        case .playPause:
            playPauseButton?.image = NSImage(named: item?.isPlaying ?? false ? pauseIconName : playIconName)!
        }
        self.updateLyricsBand()
    }

    // MARK: - Lyrics band

    /// Recomputes the shared lyrics band state (see `LyricsBandWidget` for the
    /// rendering). The band shows only when lyrics are enabled, a track with
    /// synchronized lyrics is available and a track exists — plain
    /// (unsynchronized) lyrics leave everything unchanged.
    func updateLyricsBand() {
        let enabled  = Defaults[.lyricsBandEnabled]
        let hasTrack = item?.appBundleIdentifier != nil && item?.title != nil
        let availability = hasTrack && enabled
            ? LyricsProvider.shared.availability(for: item?.title, artist: item?.artist, album: item?.album)
            : LyricsProvider.Availability.none

        var showBand = false
        var lines: [LyricsProvider.LRCLine] = []
        switch availability {
        case .ready(let track):
            showBand = true
            lines    = track.lines
        case .loading, .none:
            break
        }
        let paused = !(item?.isPlaying ?? false)

        let activeChanged = LyricsBand.isActive != showBand
        let pausedChanged = LyricsBand.isPaused  != paused
        var linesChanged  = LyricsBand.lines.count != lines.count
        if !linesChanged {
            for (index, line) in lines.enumerated() {
                if LyricsBand.lines[index].time != line.time || LyricsBand.lines[index].text != line.text {
                    linesChanged = true
                    break
                }
            }
        }

        LyricsBand.isActive  = showBand
        LyricsBand.lines     = lines
        LyricsBand.isPaused  = paused
        lyricsButton?.image  = LyricsIcons.lyricsIcon(active: showBand)

        /// The paused state of an invisible band is nothing anybody needs to
        /// see — never post while inactive, so widget init chains (item
        /// creation) can't ripple into touch bar configuration changes.
        let shouldPost = activeChanged || linesChanged || (showBand && pausedChanged)
        if shouldPost {
            let userInfo: [String: Bool] = [LyricsBand.activeUserInfoKey: showBand]
            NotificationCenter.default.post(name: LyricsBand.didChange, object: nil, userInfo: userInfo)
            NSWorkspace.shared.notificationCenter.post(name: LyricsBand.didChange, object: nil, userInfo: userInfo)
        }
    }

    /// Toggle the lyrics mode from the far-left button. The tap follows the
    /// band's VISIBILITY (not the stored preference): visible → off; not
    /// visible → on, unless no synchronized lyrics are usable for the current
    /// track, in which case the band stays as is (shake).
    @objc private func toggleLyricsBand() {
        if LyricsBand.isActive {
            Defaults[.lyricsBandEnabled] = false
            self.updateLyricsBand()
            return
        }
        switch LyricsProvider.shared.availability(for: item?.title, artist: item?.artist, album: item?.album) {
        case .ready, .loading:
            if !Defaults[.lyricsBandEnabled] {
                Defaults[.lyricsBandEnabled] = true
            }
            self.updateLyricsBand()
        case .none:
            self.shakeLyricsButton()
        }
    }

    private func shakeLyricsButton() {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.duration  = 0.30
        shake.values    = [0, -4.0, 4.0, -2.0, 0.0]
        shake.keyTimes  = [0.0, 0.25, 0.5, 0.75, 1.0]
        shake.isRemovedOnCompletion = true
        lyricsButton?.layer?.add(shake, forKey: "lyricsShake")
    }
    
    /// Handlers
    @objc private func togglePlayPause() {
        if item?.appBundleIdentifier == nil {
            /// Idle state: bring the player to the front and start playing —
            /// a plain AppleScript `playpause` launches it in the background.
            NowPlayingHelper.shared.launchDefaultPlayer()
            return
        }
        NowPlayingHelper.shared.togglePlayingState()
    }
    
    @objc private func skipToNextItem() {
        NowPlayingHelper.shared.skipToNextTrack()
    }
    
    @objc private func skipToPreviousItem() {
        NowPlayingHelper.shared.skipToPreviousTrack()
    }
    
    override func didLongPressHandler() {
        guard let id = item?.appBundleIdentifier else {
            return
        }
        NSWorkspace.shared.launchApplication(
            withBundleIdentifier: id,
            options: [],
            additionalEventParamDescriptor: nil,
            launchIdentifier: nil
        )
    }
    
}

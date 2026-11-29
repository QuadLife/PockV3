//
//  PockMainController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 21/10/2018.
//  Copyright © 2018 Pierluigi Galdi. All rights reserved.
//

import Foundation
import AppKit
import Defaults
import PockKit

/// Custom identifiers
extension NSTouchBar.CustomizationIdentifier {
    static let pockTouchBar = "PockTouchBar"
}
extension NSTouchBarItem.Identifier {
    static let pockSystemIcon = NSTouchBarItem.Identifier("Pock")
    static let dockView       = NSTouchBarItem.Identifier("Dock")
    static let escButton      = NSTouchBarItem.Identifier("Esc")
    static let controlCenter  = NSTouchBarItem.Identifier("ControlCenter")
    static let nowPlaying     = NSTouchBarItem.Identifier("NowPlaying")
    static let status         = NSTouchBarItem.Identifier("Status")
    static let lyricsBand     = NSTouchBarItem.Identifier("LyricsBand")
}

class PockMainController: PKTouchBarController {

    required override init() {
        super.init()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadScreenEdgeController),
                                               name: .shouldReloadScreenEdgeController,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(lyricsBandStateChanged(_:)),
                                               name: LyricsBand.didChange,
                                               object: nil)
    }

    /// While the lyrics band is visible the Dock and Control Center widgets are
    /// removed from the bar; the band sits as a flexible item (Dock pattern).
    /// Option A: the band reaches the bar's right end. Option B: the Status
    /// block keeps its place after the band (its own A/B toggle follows it).
    @objc private func lyricsBandStateChanged(_ notification: Notification) {
        let active = notification.userInfo?[LyricsBand.activeUserInfoKey] as? Bool ?? LyricsBand.isActive
        self.updateLyricsBarLayout(active: active)
    }

    private var lyricsLayoutKey: (active: Bool, keepStatus: Bool)?
    private var lyricsBandWidthConstraint: NSLayoutConstraint?
    /// Geometry captured BEFORE the row is stripped: the band's leading edge
    /// (music controls + gap), the row's full width and the Status block's
    /// left edge when it was measurable. All width decisions are made from
    /// these — nothing ever re-lays the row after the fresh items paint.
    private var lyricsItemLeading: CGFloat = 0
    private var lyricsRowWidthHint: CGFloat = 0
    private var lyricsStatusEdgeHint: CGFloat = 0
    /// The scrolling band view: a single long-lived instance, created here so
    /// every band widget reuses it (its width constraint sticks across
    /// widget recreations).
    private let lyricsBandSharedView: LyricsBandView = {
        let view = LyricsBandView(frame: NSRect(x: 0, y: 0, width: 80, height: 30))
        view.isHidden = true
        LyricsBand.bandView = view
        return view
    }()

    private func captureLyricsGeometry() {
        if let npItemView = cachedItems[.nowPlaying]?.view, npItemView.window != nil {
            let npRect = npItemView.convert(npItemView.bounds, to: nil)
            if npRect.width > 0 {
                lyricsItemLeading = npRect.maxX + 6.0
            }
            var cursor: NSView? = npItemView
            while let step = cursor {
                if NSStringFromClass(type(of: step)) == "NSTouchBarView" {
                    if step.bounds.width > 0 {
                        lyricsRowWidthHint = step.bounds.width
                    }
                    break
                }
                cursor = step.superview
            }
        }
        if let statusItemView = cachedItems[.status]?.view, statusItemView.window != nil {
            let statusRect = statusItemView.convert(statusItemView.bounds, to: nil)
            if statusRect.width > 0 {
                lyricsStatusEdgeHint = statusRect.minX
            }
        }
    }

    /// Mutating `defaultItemIdentifiers` while the touch bar is building its
    /// items (e.g. from `makeItemForIdentifier`, through the widget init
    /// chains) raises NSGenericException and kills the presentation. Always
    /// apply the switch outside that call stack.
    private func updateLyricsBarLayout(active: Bool) {
        self.setMouseEdgeSuppressed(active)
        let keepStatus = active ? Defaults[.lyricsBandKeepStatus] : false
        guard lyricsLayoutKey?.0 != active || lyricsLayoutKey?.1 != keepStatus else { return }
        lyricsLayoutKey = (active, keepStatus)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self] in
            guard let self = self else { return }
            /// PHASE 1 — capture the geometry while every widget is in place,
            /// then strip the row to the always-painted Now Playing item. The
            /// touch bar drops its own (stale) item objects for everything
            /// that leaves; freshly created items paint, re-used ones don't.
            /// The mouse registry empties too: two live Dock instances would
            /// both handle every touch (double launches across old layouts).
            self.captureLyricsGeometry()
            /// The band's width is pinned BEFORE the strip: the constraint
            /// lives on the shared band view, so the item enters the bar with
            /// its final geometry — nothing re-lays the row after the fresh
            /// items paint (any later change un-paints the Status). A
            /// flexible item's content also paints from the row's left edge
            /// on macOS 27, so flexible sizing cannot be trusted.
            if active, lyricsRowWidthHint > 0, lyricsItemLeading > 0 {
                let rightEnd: CGFloat = (keepStatus && lyricsStatusEdgeHint > 0) ? lyricsStatusEdgeHint : lyricsRowWidthHint
                let width = max(60.0, rightEnd - lyricsItemLeading - 30.0 - 2.0)
                lyricsBandWidthConstraint?.isActive = false
                lyricsBandWidthConstraint = nil
                let constraint = lyricsBandSharedView.widthAnchor.constraint(equalToConstant: width)
                constraint.priority = NSLayoutConstraint.Priority(999)
                constraint.isActive = true
                lyricsBandWidthConstraint = constraint
            }else if !active {
                lyricsBandWidthConstraint?.isActive = false
                lyricsBandWidthConstraint = nil
            }
            self.touchBar?.defaultItemIdentifiers = [ .nowPlaying ]
            self.mouseAwareItems.removeAll()
            self.cachedItems[.lyricsBand]   = nil
            self.cachedItems[.dockView]     = nil
            self.cachedItems[.controlCenter] = nil
            self.cachedItems[.status]       = nil
            /// PHASE 2 — insert the target layout with brand-new widgets.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self = self else { return }
                if active {
                    if keepStatus {
                        self.touchBar?.defaultItemIdentifiers = [ .nowPlaying, .lyricsBand, .status ]
                    }else {
                        self.touchBar?.defaultItemIdentifiers = [ .nowPlaying, .lyricsBand ]
                    }
                }else {
                    self.touchBar?.defaultItemIdentifiers = [ .nowPlaying, .dockView, .controlCenter, .status ]
                }
                /// Reconcile the registries with what the bar actually holds
                /// (never forces `.lyricsBand` — the bar creates it naturally):
                /// `item(forIdentifier:)` registers whatever exists.
                let reconciliationIds: [NSTouchBarItem.Identifier] = [ .nowPlaying, .dockView, .controlCenter, .status ]
                for identifier in reconciliationIds {
                    if let barItem = self.touchBar?.item(forIdentifier: identifier),
                       let widgetItem = barItem as? PKWidgetTouchBarItem {
                        self.cachedItems[identifier] = widgetItem
                        if widgetItem.screenEdgeMouseDelegate != nil {
                            self.mouseAwareItems[identifier] = widgetItem
                        }
                    }
                }
                /// Refresh the geometry hints (the Status may now be measurable).
                self.captureLyricsGeometry()
            }
        }
    }

    override var systemTrayItem: NSCustomTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: .pockSystemIcon)
        item.view = NSButton(image: #imageLiteral(resourceName: "pock-inner-icon"), target: self, action: #selector(presentFromSystemTrayItem))
        return item
    }
    override var systemTrayItemIdentifier: NSTouchBarItem.Identifier? { return .pockSystemIcon }

    deinit {
        WidgetsDispatcher.default.clearLoadedWidgets()
        edgeController?.tearDown(invalidate: true)
        edgeController = nil
        if !isProd { print("[PockMainController]: Deinit Pock main controller") }
    }

    override func didLoad() {
        WidgetsDispatcher.default.loadInstalledWidget() { widgets in
            self.touchBar?.customizationIdentifier              = .pockTouchBar
            self.touchBar?.defaultItemIdentifiers               = [.nowPlaying, .dockView, .controlCenter, .status]
            self.touchBar?.customizationAllowedItemIdentifiers  = [.escButton, .dockView, .controlCenter, .nowPlaying, .status]

            let customizableIds: [NSTouchBarItem.Identifier] = widgets.map({ $0.identifier })
            self.touchBar?.customizationAllowedItemIdentifiers.append(contentsOf: customizableIds)

            super.awakeFromNib()
            /// Restore the lyrics layout if the band was active when the bar was
            /// re-presented (minimized/reshown): the fresh nib starts from normal.
            self.updateLyricsBarLayout(active: LyricsBand.isActive)
        }
        /// Mouse support: give the Touch Bar views a moment to load, then install
        /// the screen edge tracker (re-created on every `present()`).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { return }
            self.parentView = self.touchBarView
            if self.parentView != nil {
                self.reloadScreenEdgeController()
            }else {
                /// The Touch Bar window may not exist yet — try again shortly.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    guard let self = self else { return }
                    self.parentView = self.touchBarView
                    self.reloadScreenEdgeController()
                }
            }
        }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        if let item = cachedItems[identifier] {
            return item
        }
        var widget: PKWidget?
        switch identifier {
        /// Esc button
        case .escButton:
            widget = EscWidget()
        /// Dock widget
        case .dockView:
            widget = DockWidget()
        /// ControlCenter widget
        case .controlCenter:
            widget = ControlCenterWidget()
        /// NowPlaying widget
        case .nowPlaying:
            widget = NowPlayingWidget()
        /// Lyrics band widget
        case .lyricsBand:
            widget = LyricsBandWidget()
        /// Status widget
        case .status:
            widget = StatusWidget()
        default:
            widget = WidgetsDispatcher.default.loadedWidgets[identifier]
        }
        guard widget != nil else { return nil }
        let item = PKWidgetTouchBarItem(widget: widget!)
        cachedItems[identifier] = item
        if let widgetItem = item as? PKWidgetTouchBarItem, widgetItem.screenEdgeMouseDelegate != nil {
            /// Mouse support must survive the lyrics-mode cache purges: the
            /// Dock handles right-click/scroll even while outside the bar.
            mouseAwareItems[identifier] = widgetItem
        }
        return item
    }

    // MARK: - Mouse support (ported from PockKit v1 `PKTouchBarMouseController`)

    /// The screen edge tracker: an invisible 10pt window along the bottom edge
    /// of the screen which forwards mouse events to the Touch Bar.
    private var edgeController: PKScreenEdgeController?
    private var cursorView: NSView?
    private var draggingInfoView: PKDraggingInfoView?
    private var parentView: NSView?
    private var cachedItems: [NSTouchBarItem.Identifier: NSTouchBarItem] = [:]

    /// The actual Touch Bar view, discovered through a private API.
    private var touchBarView: NSView? {
        /// 1. Legacy (macOS < 27): `NSFunctionRow._topLevelViews()`.
        if let functionRowClass = NSClassFromString("NSFunctionRow"),
           class_getClassMethod(functionRowClass, NSSelectorFromString("_topLevelViews")) != nil,
           let result = (functionRowClass as? NSObject.Type)?.perform(NSSelectorFromString("_topLevelViews")),
           let views = result.takeUnretainedValue() as? [NSView],
           let view = views.last {
            NSLog("[Pock][Mouse] Touch Bar view found via NSFunctionRow._topLevelViews().")
            return view
        }
        /// 2. macOS 27+: Pock's own widget views (e.g. the Dock scrubber) are
        /// rendered inside the Touch Bar window — walk up to its `NSTouchBarView`.
        for item in cachedItems.values {
            guard let widgetItem = item as? PKWidgetTouchBarItem else {
                continue
            }
            var view: NSView? = widgetItem.view
            while let current = view {
                if NSStringFromClass(type(of: current)) == "NSTouchBarView" {
                    NSLog("[Pock][Mouse] Touch Bar view found via NSTouchBarView superview chain.")
                    return current
                }
                view = current.superview
            }
            if let window = widgetItem.view.window {
                NSLog("[Pock][Mouse] Touch Bar view not found, using widget window contentView (class: %@).", NSStringFromClass(type(of: window)))
                return window.contentView
            }
        }
        NSLog("[Pock][Mouse] Touch Bar view not found.")
        return nil
    }

    private var mouseAwareItems: [NSTouchBarItem.Identifier: PKWidgetTouchBarItem] = [:]
    private var mouseDelegates: [PKScreenEdgeMouseDelegate] {
        var seen = Set<ObjectIdentifier>()
        var result: [PKScreenEdgeMouseDelegate] = []
        for item in Array(mouseAwareItems.values) + Array(cachedItems.values) {
            guard let widgetItem = item as? PKWidgetTouchBarItem,
                  let delegate = widgetItem.screenEdgeMouseDelegate else {
                continue
            }
            let key = ObjectIdentifier(delegate as AnyObject)
            if seen.insert(key).inserted {
                result.append(delegate)
            }
        }
        return result
    }

    /// While the lyrics band is visible the dock icons are not on the bar:
    /// the mouse cursor has nothing to act on, so it stays hidden until the
    /// band is turned off.
    private var mouseSuppressedByLyrics: Bool = false

    private func setMouseEdgeSuppressed(_ suppressed: Bool) {
        guard mouseSuppressedByLyrics != suppressed else { return }
        mouseSuppressedByLyrics = suppressed
        if suppressed {
            edgeController?.window?.setIsVisible(false)
        }else {
            edgeController?.window?.setIsVisible(self.isVisible)
        }
    }

    @objc func reloadScreenEdgeController() {
        edgeController?.tearDown(invalidate: true)
        edgeController = nil
        guard Defaults[.mouseSupportEnabled], let parentView = self.parentView else {
            return
        }
        let color: NSColor = Defaults[.showTrackingArea] ? .systemBlue : .clear
        edgeController = PKScreenEdgeController(mouseDelegate: self, parentView: parentView, barColor: color)
        if mouseSuppressedByLyrics {
            edgeController?.window?.setIsVisible(false)
        }
    }

    override func visibilityDidChange(_ visible: Bool) {
        edgeController?.window?.setIsVisible(visible && !mouseSuppressedByLyrics)
        if !visible {
            showCursor(nil, at: nil)
            showDraggingInfo(nil, filepath: nil)
        }
    }

    private func forwardToMouseDelegates(_ body: (PKScreenEdgeMouseDelegate) -> Void) {
        mouseDelegates.forEach(body)
    }

    // MARK: Cursor / dragging info views

    private func showCursor(_ cursor: NSCursor?, at location: NSPoint?) {
        cursorView?.removeFromSuperview()
        cursorView = nil
        guard let cursor = cursor, let location = location, let parentView = parentView else {
            return
        }
        cursorView = NSImageView(image: cursor.image)
        cursorView?.frame.size = NSSize(width: 20, height: 20)
        cursorView?.wantsLayer = true
        parentView.addSubview(cursorView!)
        cursorView?.layer?.zPosition = 999
        updateCursorLocation(location)
    }

    private func updateCursorLocation(_ location: NSPoint?) {
        guard let location = location else {
            return
        }
        cursorView?.frame.origin = location
    }

    private func showDraggingInfo(_ info: NSDraggingInfo?, filepath: String?) {
        draggingInfoView?.removeFromSuperview()
        draggingInfoView = nil
        guard let info = info, let filepath = filepath, let parentView = parentView else {
            return
        }
        draggingInfoView = PKDraggingInfoView(filepath: URL(fileURLWithPath: filepath))
        draggingInfoView?.wantsLayer = true
        parentView.addSubview(draggingInfoView!, positioned: .below, relativeTo: cursorView)
        draggingInfoView?.layer?.zPosition = 998
        updateDraggingInfoLocation(info.draggingLocation, animated: false)
    }

    private func updateDraggingInfoLocation(_ location: NSPoint, animated: Bool = true) {
        guard let view = draggingInfoView else {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.1275 : 0), execute: {
            view.frame.origin = NSPoint(x: location.x - view.frame.width + 8, y: location.y)
        })
    }

}

// MARK: - PKScreenEdgeMouseDelegate
extension PockMainController: PKScreenEdgeMouseDelegate {

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseEnteredAtLocation location: NSPoint, in view: NSView) {
        showCursor(.arrow, at: location)
        forwardToMouseDelegates({ $0.screenEdgeController(controller, mouseEnteredAtLocation: location, in: view) })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseMovedAtLocation location: NSPoint, in view: NSView) {
        updateCursorLocation(location)
        forwardToMouseDelegates({ $0.screenEdgeController(controller, mouseMovedAtLocation: location, in: view) })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
        forwardToMouseDelegates({ $0.screenEdgeController(controller, mouseClickAtLocation: location, in: view) })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseRightClickAtLocation location: NSPoint, in view: NSView) {
        guard Defaults[.dockContextMenuEnabled] else { return }
        forwardToMouseDelegates({
            $0.screenEdgeController?(controller, mouseRightClickAtLocation: location, in: view)
        })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseExitedAtLocation location: NSPoint, in view: NSView) {
        showCursor(nil, at: nil)
        showDraggingInfo(nil, filepath: nil)
        forwardToMouseDelegates({ $0.screenEdgeController(controller, mouseExitedAtLocation: location, in: view) })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, mouseScrollWithDelta delta: CGFloat, atLocation location: NSPoint, in view: NSView) {
        forwardToMouseDelegates({
            $0.screenEdgeController?(controller, mouseScrollWithDelta: delta, atLocation: location, in: view)
        })
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, draggingEntered info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
        showDraggingInfo(info, filepath: filepath)
        updateCursorLocation(info.draggingLocation)
        for delegate in mouseDelegates {
            if let operation = delegate.screenEdgeController?(controller, draggingEntered: info, filepath: filepath, in: view) {
                return operation
            }
        }
        return NSDragOperation()
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, draggingUpdated info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
        updateCursorLocation(info.draggingLocation)
        updateDraggingInfoLocation(info.draggingLocation)
        for delegate in mouseDelegates {
            if let operation = delegate.screenEdgeController?(controller, draggingUpdated: info, filepath: filepath, in: view) {
                return operation
            }
        }
        return NSDragOperation()
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, performDragOperation info: NSDraggingInfo, filepath: String, in view: NSView) -> Bool {
        for delegate in mouseDelegates {
            if let result = delegate.screenEdgeController?(controller, performDragOperation: info, filepath: filepath, in: view) {
                return result
            }
        }
        return false
    }

    func screenEdgeController(_ controller: PKScreenEdgeController, draggingEnded info: NSDraggingInfo, in view: NSView) {
        showDraggingInfo(nil, filepath: nil)
        forwardToMouseDelegates({
            $0.screenEdgeController?(controller, draggingEnded: info, in: view)
        })
    }

}
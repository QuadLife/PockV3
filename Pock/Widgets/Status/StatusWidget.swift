//
//  StatusWidget.swift
//  Pock
//
//  Created by Pierluigi Galdi on 23/02/2019.
//  Copyright © 2019 Pierluigi Galdi. All rights reserved.
//

import Foundation

class StatusWidget: PKWidget {
    
    var identifier: NSTouchBarItem.Identifier = NSTouchBarItem.Identifier.status
    var customizationLabel: String            = "Status".localized
    var view: NSView!
    
    /// Core
    private var statusElements: [StatusItem] = [
        SWifiItem(),
        SLangItem(),
        SPowerItem(),
        SClockItem()
    ]
    private var statusElementViews: [String: NSView] = [:]
    
    /// UI
    private var stackView: NSStackView!
    
    required init() {
        self.customizationLabel = "Status".localized
        self.initStackView()
        self.view = stackView
        /// Load the items right away (not at `viewDidAppear`): the touch bar
        /// measures this item's cell at placement, and an empty stack yields a
        /// 16pt-tall cell that clips the whole content out of view.
        self.loadStatusElements()
    }

    deinit {
        statusElementViews.removeAll()
        statusElements.removeAll()
    }

    func viewDidAppear() {
        self.loadStatusElements()
        NSWorkspace.shared.notificationCenter.addObserver(forName: .shouldReloadStatusWidget, object: nil, queue: .main, using: { [weak self] _ in
            self?.loadStatusElements(needsUnload: true)
        })
    }
    
    func viewWillDisappear() {
        self.statusElements.forEach({ $0.didUnload() })
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    
    private func initStackView() {
        stackView = NSStackView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        stackView.orientation  = .horizontal
        stackView.alignment    = .centerY
        /// `.fill` keeps each item at its natural height (fillProportionally
        /// stretches children per re-layout, which made the battery label
        /// bounce). The pinned height keeps the cell measurement right — an
        /// unmeasured cell gets clipped to ~16pt and paints nothing.
        stackView.distribution = .fill
        stackView.spacing      = 8
        stackView.snp.makeConstraints({ m in
            m.height.equalTo(30)
        })
    }
    
    private func clearStackView() {
        stackView.arrangedSubviews.forEach({ subview in
            stackView.removeView(subview)
        })
    }
    
    private func loadStatusElements(needsUnload: Bool = false) {
        clearStackView()
        statusElements.filter({ $0.enabled }).forEach({ item in
            if needsUnload {
                item.didUnload()
            }
            item.didLoad()
            statusElementViews[item.title] = item.view
            item.reload()
            stackView.addArrangedSubview(item.view)
        })
    }
}

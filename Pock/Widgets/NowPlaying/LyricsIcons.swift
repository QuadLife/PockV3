//
//  LyricsIcons.swift
//  Pock
//
//  Created by Julien on 29/11/2026.
//  Copyright © 2026 Pierluigi Galdi. All rights reserved.
//

import Foundation
import AppKit

/// Template-free vector icons for the lyrics band (drawn once, cached statically).
enum LyricsIcons {

    static let inactiveTint = NSColor(calibratedWhite: 0.86, alpha: 1.0)
    static let activeTint   = NSColor(calibratedRed: 0.25, green: 0.65, blue: 1.00, alpha: 1.0)

    /// A music note next to two text lines — the lyrics toggle button.
    static func lyricsIcon(active: Bool) -> NSImage {
        return drawIcon(size: 18, tint: active ? activeTint : inactiveTint) { rect in
            let stroke = NSBezierPath()
            stroke.lineWidth = 1.6
            stroke.lineCapStyle = .round

            // Two text lines, left half
            stroke.move(to: NSPoint(x: 2.5, y: 7.0))
            stroke.line(to: NSPoint(x: 9.5, y: 7.0))
            stroke.move(to: NSPoint(x: 2.5, y: 3.5))
            stroke.line(to: NSPoint(x: 8.0, y: 3.5))

            // Note head + stem, right half
            stroke.appendArc(withCenter: NSPoint(x: 12.6, y: 3.4), radius: 1.9, startAngle: 0, endAngle: 360)
            stroke.move(to: NSPoint(x: 14.5, y: 4.0))
            stroke.line(to: NSPoint(x: 14.5, y: 11.5))
            stroke.line(to: NSPoint(x: 15.5, y: 10.8))

            stroke.stroke()
        }
    }

    /// A double horizontal arrow — the A/B layout toggle shown at the far right.
    static func layoutToggleIcon() -> NSImage {
        return drawIcon(size: 18, tint: inactiveTint) { rect in
            let stroke = NSBezierPath()
            stroke.lineWidth = 1.6
            stroke.lineCapStyle = .round
            stroke.lineJoinStyle = .round

            // Left chevron, right chevron, horizontal line between them
            stroke.move(to: NSPoint(x: 5.5, y: 13.0))
            stroke.line(to: NSPoint(x: 2.0, y: 9.0))
            stroke.line(to: NSPoint(x: 5.5, y: 5.0))
            stroke.move(to: NSPoint(x: 12.5, y: 13.0))
            stroke.line(to: NSPoint(x: 16.0, y: 9.0))
            stroke.line(to: NSPoint(x: 12.5, y: 5.0))
            stroke.move(to: NSPoint(x: 2.5, y: 9.0))
            stroke.line(to: NSPoint(x: 15.5, y: 9.0))

            stroke.stroke()
        }
    }

    private static func drawIcon(size: CGFloat, tint: NSColor, drawing block: (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        tint.setStroke()
        block(NSRect(x: 0, y: 0, width: size, height: size))
        image.unlockFocus()
        return image
    }
}

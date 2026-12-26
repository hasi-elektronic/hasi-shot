import AppKit

/// Sichtbare Fenster anderer Apps für die Fensteraufnahme.
enum WindowFinder {
    /// Vorne → hinten, in Quartz-Koordinaten (Ursprung oben links des Hauptbildschirms).
    static func visibleWindows() -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let myPID = Int(ProcessInfo.processInfo.processIdentifier)
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int) != myPID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            return rect.width >= 40 && rect.height >= 40 ? rect : nil
        }
    }

    /// Quartz → lokale, geflippte Koordinaten (Punkte) eines Bildschirms.
    static func localRects(_ rects: [CGRect], on screen: NSScreen) -> [CGRect] {
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let offsetY = mainHeight - screen.frame.maxY
        return rects.map { CGRect(x: $0.minX - screen.frame.minX, y: $0.minY - offsetY, width: $0.width, height: $0.height) }
    }
}

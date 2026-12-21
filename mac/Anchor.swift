import AppKit
extension PreferencesApp {
    func computeAnchoredFrame(forWidth w: CGFloat, height h: CGFloat) -> NSRect {
        #if RUST_PANEL
        func box(_ r: NSRect) -> PanelRect {
            PanelRect(x: r.minX, y: r.minY, w: r.width, h: r.height)
        }
        #else
        let edgeMargin: CGFloat = 10
        let barGap: CGFloat = 6
        #endif

        if let btn = statusItem?.button, let btnWin = btn.window {
            let btnRectInWin = btn.convert(btn.bounds, to: nil)
            let btnScreen = btnWin.convertToScreen(btnRectInWin)
            let screen = btnWin.screen
                ?? NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: btnScreen.midX, y: btnScreen.midY)) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
            let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1496, height: 940)
            let fullFrame = screen?.frame ?? vf

            #if RUST_PANEL
            var frame = PanelRect()
            if panel_anchor(box(btnScreen), box(vf), box(fullFrame), w, h, &frame) {
                return NSRect(x: frame.x, y: frame.y, width: frame.w, height: frame.h)
            }
            #else
            // Guard against uninitialized (0, 0) status-item frame before macOS finishes menu bar layout
            let inMenuBarBand = btnScreen.width >= 8 &&
                                btnScreen.height >= 8 &&
                                btnScreen.maxY >= vf.maxY - 4 &&
                                btnScreen.minY >= vf.maxY - 64 &&
                                btnScreen.minX >= fullFrame.minX &&
                                btnScreen.maxX <= fullFrame.maxX + 4

            if inMenuBarBand {
                // Align cleanly under the status icon (like macOS Wi-Fi button):
                // center under icon by default, and shift smoothly left/right if near either screen edge
                // so the entire panel is ALWAYS 100% visible on screen.
                var x = btnScreen.midX - w * 0.5
                if x + w > vf.maxX - edgeMargin {
                    x = vf.maxX - w - edgeMargin
                }
                if x < vf.minX + edgeMargin {
                    x = vf.minX + edgeMargin
                }
                let topAnchor = min(btnScreen.minY, vf.maxY) - barGap
                let y = max(vf.minY + edgeMargin, topAnchor - h)
                return NSRect(x: round(x), y: round(y), width: w, height: h)
            }
            #endif
        }

        // Clean top-right menu-bar fallback before statusItem window finishes initial placement
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1496, height: 940)
        #if RUST_PANEL
        let frame = panel_corner(box(vf), w, h)
        return NSRect(x: frame.x, y: frame.y, width: frame.w, height: frame.h)
        #else
        return NSRect(
            x: round(vf.maxX - w - edgeMargin),
            y: round(vf.maxY - h - barGap),
            width: w,
            height: h
        )
        #endif
    }

}

import AppKit
import Foundation

// Replace persistence only. No test writes user defaults, touches windows, or starts an app.
@MainActor final class PanelDefaults {
    static let standard = PanelDefaults()
    var choice: String?
    func string(forKey key: String) -> String? { choice }
    func set(_ value: String, forKey key: String) { choice = value }
}
@MainActor enum PanelLocale {
    static var tags: [String]?
    static var preferredLanguages: [String] { tags ?? Locale.preferredLanguages }
}

struct Display {
    let visibleFrame: NSRect
    let frame: NSRect
    static let main: Display? = Display(visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 864),
                                        frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
    static let screens: [Display] = [main!]
}
struct FakeWindow {
    let screen: Display?
    func convertToScreen(_ value: NSRect) -> NSRect { value }
}
struct Anchor {
    let window: FakeWindow?
    let bounds: NSRect
    func convert(_ value: NSRect, to other: Any?) -> NSRect { value }
}
struct Status { let button: Anchor? }
struct Layout { let statusItem: Status? }

@MainActor final class Badge {
    static let testerBundleID = "com.skypro.tester"
    var isTestLabRunning = false
    var isWindowVisible = false
    let allReady = true
    // Stand-ins for the two observer tokens. Only the bundle lookup itself runs.
    var testerLaunchObserver: NSObject? = NSObject()
    var testerTerminateObserver: NSObject? = NSObject()
}

@main @MainActor struct PanelBench {
    static let tags = ["v0.0.4", " v1.0.0-beta2 ", "v0..4", "1.2.0.0", "", "V2.04", "1.2.3.4+5",
                       "0.0.9", "0.9.20", "V0.01.2-x", "3.0.11", "01.002.000", "+1.5", "8.X", "2.1.4"]
    static let edgeCases = ["\t\rV0.0.4\n", "中.0.1", "V\u{301}.0.1", "v0.7-\u{301}rc", "+7", "1\0v.0.5",
                            "9223372036854775808", "0.-4.1", "1.1.9", "..1", "v", "  ", "\u{200b}V4.9",
                            "V0.0.4-alpha", "0.0.4.0", "0.0.0..1", "０.9", "1.0+6"]
    @inline(never) static func geometry(_ i: Int) -> NSRect {
        let offset = i % 3 == 0 ? -1512.0 : 0.0
        let screen = Display(visibleFrame: NSRect(x: offset, y: 23, width: 1512, height: 913),
                             frame: NSRect(x: offset, y: 0, width: 1512, height: 960))
        let rect = NSRect(x: offset + Double((i * 137) % 1521) + 0.5,
                          y: i % 13 == 1 ? 0 : 936, width: i % 31 == 0 ? 6 : 22, height: 24)
        let anchor = Anchor(window: FakeWindow(screen: screen), bounds: rect)
        let layout = Layout(statusItem: i % 19 == 0 ? nil : Status(button: anchor))
        return layout.computeAnchoredFrame(forWidth: 356, height: Double(140 + i % 900))
    }

    static func contracts() {
        PanelLocale.tags = ["fr", "ZH-HK", "en"]
        let l = L10n.shared
        var changes = 0
        l.onChanged = { changes += 1 }
        for choice in [AppLanguageSetting.auto,.en,.zh,.auto,.auto] {
            l.setLanguage(choice)
            print(l.systemAutoLabel, l.setting.rawValue, l.lang, changes, PanelDefaults.standard.choice ?? "-")
        }
        for langs in [[], ["Z"], ["fr","en","zh"], ["zh","en"], ["de","ZH-cn"], ["日本語"]] {
            PanelLocale.tags = langs
            print(L10n.detectSystemLanguage())
        }
        let all = tags + edgeCases
        for raw in all {
            print(AppVersion.normalized(raw).debugDescription)
            print(all.map { AppVersion.isNewer(raw, than: $0) ? "1" : "0" }.joined())
        }
        for i in 0..<3000 {
            let r = geometry(i)
            print(i, r.origin.x, r.origin.y, r.width, r.height)
        }
        let b = Badge()
        for visible in [false,true] {
            b.isWindowVisible = visible
            for force in [true,false] {
                b.refresh(forceNotify: force)
                print(visible, force, b.isTestLabRunning, b.desiredPollInterval())
            }
        }
        #if RUST_PANEL
        let before = changes
        PanelLocale.tags = ["en"]
        l.refreshSystemLanguage()
        guard l.setting == .auto, l.lang == .en, l.systemAutoLabel == "System (English)",
              changes == before + 1 else { exit(20) }
        l.setLanguage(.zh)
        _ = l.systemAutoLabel
        PanelLocale.tags = ["zh"]
        l.refreshSystemLanguage()
        guard l.setting == .zh, l.lang == .zh, l.systemAutoLabel == "跟随系统 (中文)",
              changes == before + 2 else { exit(21) }
        #endif
        print("OK")
    }

    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3, let n = Int(args[2]), n > 0, n <= 1_000_000 else { exit(64) }
        let mode = args[1]
        if mode == "contracts" { contracts(); return }
        var digest: UInt64 = 0xcbf29ce484222325
        func add(_ v: Int) { digest = (digest ^ UInt64(bitPattern: Int64(v))) &* 0x100000001b3 }
        let l = L10n.shared
        // ViewModel initializes the local release string once, not once per render.
        let local = AppVersion.current
        func preferences(_ i: Int) {
            if i % 2048 == 0 { l.setLanguage([.auto, .zh, .en][(i / 2048) % 3]) }
            add(l.systemAutoLabel.utf8.count)
            add(l.s("检查更新…", "Check for Updates…").utf8.count)
            add(local.utf8.count)
        }
        func version(_ i: Int) {
            let remote = AppVersion.normalized(tags[i % tags.count])
            add(remote.utf8.count)
            add(AppVersion.isNewer(remote, than: tags[(i / tags.count) % tags.count]) ? 1 : 0)
        }
        func layout(_ i: Int) {
            let r = geometry(i)
            add(Int(r.origin.x)); add(Int(r.origin.y)); add(Int(r.size.height))
        }
        switch mode {
        case "prefs": for i in 0..<n { preferences(i) }
        case "version": for i in 0..<n { version(i) }
        case "layout": for i in 0..<n { layout(i) }
        case "mixed":
            for i in 0..<n { preferences(i); layout(i); version(i) }
        case "session":
            // One launch, one check, n open/close cycles, with a single language switch.
            let b = Badge()
            b.refresh(forceNotify: true)
            let remote = AppVersion.normalized("v0.0.5-beta")
            add(AppVersion.isNewer(remote, than: local) ? 1 : 0)
            for i in 0..<n {
                b.isWindowVisible = true
                b.refresh(forceNotify: true)
                layout(i)
                if i == n / 2 { l.setLanguage(l.lang == .zh ? .en : .zh) }
                add(l.systemAutoLabel.utf8.count)
                add(l.s("语言 / Language", "Language / 语言").utf8.count)
                b.isWindowVisible = false
                b.refresh(forceNotify: false)
                add(b.isTestLabRunning ? 1 : 0)
            }
        case "badge", "idle":
            let b = Badge()
            b.refresh(forceNotify: true)
            if mode == "idle" {
                preferences(0)
                let delay = b.desiredPollInterval()
                let duration = Double(n) / 1000
                guard duration >= delay else { exit(64) }
                Thread.sleep(forTimeInterval: delay)
                b.refresh(forceNotify: false)
                Thread.sleep(forTimeInterval: duration - delay)
            } else {
                for _ in 0..<n {
                    autoreleasepool { b.refresh(forceNotify: false) }
                    add(b.isTestLabRunning ? 1 : 0)
                }
            }
            b.isWindowVisible = true
            b.refresh(forceNotify: true)
            add(b.isTestLabRunning ? 1 : 0)
        default: exit(64)
        }
        print(mode, n, digest)
    }
}

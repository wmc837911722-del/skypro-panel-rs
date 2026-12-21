import Combine
import Foundation

enum AppLanguageSetting: String, CaseIterable {
    case auto = "auto"
    case zh   = "zh"
    case en   = "en"
}

enum ResolvedLanguage {
    case zh
    case en
}

#if RUST_PANEL
private func withPanelString<T>(_ value: String, _ f: (PanelString) -> T) -> T {
    var copy = value
    return copy.withUTF8 { f(PanelString(base: $0.baseAddress, size: $0.count)) }
}
#endif

@MainActor
final class L10n: ObservableObject {
    static let shared = L10n()
    private static let defaultsKey = "SDLanguageSetting"

    @Published private(set) var setting: AppLanguageSetting
    @Published private(set) var lang: ResolvedLanguage

    var onChanged: (() -> Void)?

    #if RUST_PANEL
    private var cachedSystemLabel: String?
    private var localeObserver: NSObjectProtocol?
    #endif

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? AppLanguageSetting.auto.rawValue
        let initial = AppLanguageSetting(rawValue: saved) ?? .auto
        self.setting = initial
        self.lang = Self.resolve(initial)
        #if RUST_PANEL
        // The singleton lives for the duration of the app. No polling timer.
        localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSystemLanguage()
            }
        }
        #endif
    }

    #if RUST_PANEL
    func refreshSystemLanguage() {
        cachedSystemLabel = nil
        let next = Self.resolve(setting)
        if lang != next {
            lang = next
            onChanged?()
        } else {
            // An explicit language stays selected, but the Auto label may change.
            objectWillChange.send()
        }
    }
    #endif

    static func detectSystemLanguage() -> ResolvedLanguage {
        for code in Locale.preferredLanguages {
            #if RUST_PANEL
            switch withPanelString(code, panel_language) {
            case 1: return .en
            case 2: return .zh
            default: continue
            }
            #else
            let lower = code.lowercased()
            if lower.hasPrefix("zh") {
                return .zh
            }
            if lower.hasPrefix("en") {
                return .en
            }
            #endif
        }
        return .en
    }

    private static func resolve(_ setting: AppLanguageSetting) -> ResolvedLanguage {
        switch setting {
        case .auto: return detectSystemLanguage()
        case .zh:   return .zh
        case .en:   return .en
        }
    }

    func setLanguage(_ next: AppLanguageSetting) {
        let resolved = Self.resolve(next)
        let changed = (setting != next) || (lang != resolved)
        guard changed else { return }
        setting = next
        lang = resolved
        #if RUST_PANEL
        cachedSystemLabel = nil
        #endif
        UserDefaults.standard.set(next.rawValue, forKey: Self.defaultsKey)
        onChanged?()
    }

    func s(_ zh: String, _ en: String) -> String {
        lang == .zh ? zh : en
    }

    var systemAutoLabel: String {
        #if RUST_PANEL
        if let cachedSystemLabel { return cachedSystemLabel }
        #endif
        let sys = Self.detectSystemLanguage() == .zh ? "中文" : "English"
        let label = s("跟随系统 (\(sys))", "System (\(sys))")
        #if RUST_PANEL
        cachedSystemLabel = label
        #endif
        return label
    }
}

// MARK: - Lightweight Semantic Version Comparator

enum AppVersion {
    static var current: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.0.4"
    }

    static func normalized(_ raw: String) -> String {
        #if RUST_PANEL
        let result: String? = withPanelString(raw) { text in
            var span = PanelSpan()
            guard panel_normalized(text, &span) else { return nil }
            if span.length == text.size { return raw }
            guard span.length > 0, let base = text.base else { return "" }
            let bytes = UnsafeBufferPointer(start: base + span.start, count: span.length)
            return String(decoding: bytes, as: UTF8.self)
        }
        if let result { return result }
        #endif
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        return s
    }

    private static func parts(_ raw: String) -> [Int] {
        normalized(raw)
            .split(separator: ".")
            .map { Int($0) ?? 0 }
    }

    static func isNewer(_ remote: String, than local: String) -> Bool {
        #if RUST_PANEL
        var answer = false
        let handled = withPanelString(remote) { r in
            withPanelString(local) { l in panel_newer(r, l, &answer) }
        }
        if handled { return answer }
        #endif
        let r = parts(remote)
        let l = parts(local)
        let count = max(r.count, l.count)
        guard count > 0 else { return false }
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}

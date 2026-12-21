import AppKit
import SwiftUI

@MainActor struct Preferences: View {
    @ObservedObject private var l = L10n.shared
    @MainActor private final class FormModel: ObservableObject {
        @Published var remote = ""
        @Published var comparison: Comparison?
    }
    @ObservedObject private var form = FormModel()
    private var remote: String { form.remote }
    private let version = AppVersion.current

    private enum Comparison { case newer, older, same }
    private var input: String { remote.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var result: String {
        switch form.comparison {
        case .newer: return l.s("输入的版本较新。", "The entered version is newer.")
        case .older: return l.s("输入的版本较旧。", "The entered version is older.")
        case .same: return l.s("两个版本相同。", "Both versions are equivalent.")
        case nil: return l.s("只在本机比较版本号。", "This comparison stays on your device.")
        }
    }
    private func compare() {
        guard !input.isEmpty else { return }
        if AppVersion.isNewer(remote, than: version) { form.comparison = .newer }
        else if AppVersion.isNewer(version, than: remote) { form.comparison = .older }
        else { form.comparison = .same }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "slider.horizontal.3").foregroundStyle(Color.accentColor)
                Text(l.s("外围设置", "Panel preferences")).font(.title3.bold())
                Spacer()
                Text("v" + version).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            Picker(l.s("界面语言", "Language"), selection: Binding(
                get: { l.setting }, set: { l.setLanguage($0) })) {
                Text(l.systemAutoLabel).tag(AppLanguageSetting.auto)
                Text("简体中文").tag(AppLanguageSetting.zh)
                Text("English").tag(AppLanguageSetting.en)
            }
            .pickerStyle(.menu)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text(l.s("离线版本比较", "Offline version comparison")).font(.headline)
                HStack {
                    TextField(l.s("例如 0.0.5", "For example, 0.0.5"), text: Binding(
                        get: { remote }, set: { form.remote = $0; form.comparison = nil }))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(compare)
                    Button(l.s("比较", "Compare"), action: compare)
                        .disabled(input.isEmpty).keyboardShortcut(.defaultAction)
                }
                Text(result).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(width: 372)
    }
}

@main @MainActor final class PreferencesApp: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--check-panel") {
            app.setActivationPolicy(.prohibited)
            let host = NSHostingView(rootView: Preferences())
            let size = host.fittingSize
            guard size.width >= 370, size.height > 140 else { exit(1) }
            print("Offscreen content measured", size.width, size.height)
            return
        }
        let controller = PreferencesApp()
        app.delegate = controller
        app.setActivationPolicy(.regular)
        withExtendedLifetime(controller) { app.run() }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Skypro Panel")
        status.button?.target = self
        status.button?.action = #selector(showPreferences)
        statusItem = status
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.shared.s("退出", "Quit"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let edit = NSMenu(title: L10n.shared.s("编辑", "Edit"))
        edit.addItem(withTitle: L10n.shared.s("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L10n.shared.s("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L10n.shared.s("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L10n.shared.s("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = mainMenu
        L10n.shared.onChanged = {
            let l = L10n.shared
            appMenu.items.first?.title = l.s("退出", "Quit")
            edit.title = l.s("编辑", "Edit")
            let names = [l.s("剪切", "Cut"), l.s("复制", "Copy"),
                         l.s("粘贴", "Paste"), l.s("全选", "Select All")]
            for (item, name) in zip(edit.items, names) { item.title = name }
        }
        let host = NSHostingController(rootView: Preferences())
        let panel = NSWindow(contentViewController: host)
        panel.title = "Skypro Panel"
        panel.styleMask = [.titled, .closable, .miniaturizable]
        panel.isReleasedWhenClosed = false
        panel.setContentSize(host.view.fittingSize)
        window = panel
        showPreferences()
    }

    @objc private func showPreferences() {
        guard let window else { return }
        let size = window.frame.size
        let frame = computeAnchoredFrame(forWidth: size.width, height: size.height)
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

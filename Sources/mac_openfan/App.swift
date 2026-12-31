import AppKit
import Foundation
import FanCurveCore

final class FanApplication: NSObject, NSApplicationDelegate {
    private enum Language: String, CaseIterable {
        case zh, en, ja
        var nativeTitle: String {
            switch self {
            case .zh: return "中文"
            case .en: return "English"
            case .ja: return "日本語"
            }
        }
    }

    private static let sources = ["cpu", "gpu", "motherboard", "memory", "power"]
    private static let fixedRPMs = [1600, 2000, 2500, 3000, 3500, 4000, 4500, 4750]
    private static let strings: [Language: [String: String]] = [
        .zh: [
            "connecting": "正在连接…", "auto": "自动调度", "fixed": "固定转速",
            "temperatureSource": "温度来源", "language": "语言", "quit": "退出",
            "offline": "守护进程离线", "fixedShort": "固定", "autoShort": "自动",
            "cpu": "CPU", "gpu": "GPU", "motherboard": "主板", "memory": "内存", "power": "电源",
        ],
        .en: [
            "connecting": "Connecting…", "auto": "Automatic", "fixed": "Fixed RPM",
            "temperatureSource": "Temperature source", "language": "Language", "quit": "Quit",
            "offline": "Daemon offline", "fixedShort": "Fixed", "autoShort": "Auto",
            "cpu": "CPU", "gpu": "GPU", "motherboard": "Motherboard", "memory": "Memory", "power": "Power",
        ],
        .ja: [
            "connecting": "接続中…", "auto": "自動調整", "fixed": "固定回転数",
            "temperatureSource": "温度ソース", "language": "言語", "quit": "終了",
            "offline": "デーモンオフライン", "fixedShort": "固定", "autoShort": "自動",
            "cpu": "CPU", "gpu": "GPU", "motherboard": "マザーボード", "memory": "メモリ", "power": "電源",
        ],
    ]

    private let socketPath = "/var/run/mac_openfan.sock"
    private let socketQueue = DispatchQueue(label: "com.local.mac_openfan.socket")
    private var status: [String: Any] = [:]
    private var source = "cpu"
    private var refreshing = false
    private var timer: Timer?
    private var statusItem: NSStatusItem?
    private var fanMenu: NSMenu!
    private var statusMenuItem: NSMenuItem?
    private var autoMenuItem: NSMenuItem?
    private var fixedMenuItems: [Int: NSMenuItem] = [:]
    private var sourceMenuItems: [String: NSMenuItem] = [:]
    private var languageMenuItems: [Language: NSMenuItem] = [:]

    private var language: Language {
        get {
            if let raw = UserDefaults.standard.string(forKey: "mac_openfan.language"),
               let value = Language(rawValue: raw) { return value }
            let identifier = Locale.current.identifier
            if identifier.hasPrefix("zh") { return .zh }
            if identifier.hasPrefix("ja") { return .ja }
            return .en
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mac_openfan.language") }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let saved = UserDefaults.standard.string(forKey: "mac_openfan.source"),
           Self.sources.contains(saved) {
            source = saved
        }
        fanMenu = makeMenu()
        // Fixed width keeps neighboring menu extras still when digits change.
        statusItem = NSStatusBar.system.statusItem(withLength: 83)
        statusItem?.menu = fanMenu
        statusItem?.button?.image = NSImage(systemSymbolName: "fan", accessibilityDescription: nil)
        statusItem?.button?.imagePosition = .imageLeft
        statusItem?.button?.toolTip = "mac_openfan"
        if let button = statusItem?.button {
            let size = button.font?.pointSize ?? NSFont.systemFontSize
            button.font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        }
        updateInterface()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }

    private func L(_ key: String) -> String {
        Self.strings[language]?[key] ?? Self.strings[.en]?[key] ?? key
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        autoMenuItem = nil
        fixedMenuItems = [:]
        sourceMenuItems = [:]
        languageMenuItems = [:]
        let statusItem = NSMenuItem(title: L("connecting"), action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        statusMenuItem = statusItem
        menu.addItem(statusItem)
        menu.addItem(.separator())

        let autoItem = NSMenuItem(title: L("auto"), action: #selector(setAuto), keyEquivalent: "")
        autoItem.target = self
        autoMenuItem = autoItem
        menu.addItem(autoItem)

        let fixedMenu = NSMenu(title: L("fixed"))
        for rpm in Self.fixedRPMs {
            let item = NSMenuItem(title: "\(rpm) RPM", action: #selector(setFixed(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rpm
            fixedMenuItems[rpm] = item
            fixedMenu.addItem(item)
        }
        let fixedItem = NSMenuItem(title: L("fixed"), action: nil, keyEquivalent: "")
        fixedItem.submenu = fixedMenu
        menu.addItem(fixedItem)

        let sourceMenu = NSMenu(title: L("temperatureSource"))
        for key in Self.sources {
            let item = NSMenuItem(title: L(key), action: #selector(setSource(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            sourceMenuItems[key] = item
            sourceMenu.addItem(item)
        }
        let sourceItem = NSMenuItem(title: L("temperatureSource"), action: nil, keyEquivalent: "")
        sourceItem.submenu = sourceMenu
        menu.addItem(sourceItem)

        let languageMenu = NSMenu(title: L("language"))
        for value in Language.allCases {
            let item = NSMenuItem(title: value.nativeTitle, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value.rawValue
            languageMenuItems[value] = item
            languageMenu.addItem(item)
        }
        let languageItem = NSMenuItem(title: L("language"), action: nil, keyEquivalent: "")
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L("quit"), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    @objc private func setAuto() {
        send(["command": "auto"])
    }

    @objc private func setFixed(_ sender: NSMenuItem) {
        guard let rpm = sender.representedObject as? Int else { return }
        send(["command": "fixed", "rpm": rpm])
    }

    @objc private func setSource(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        source = key
        UserDefaults.standard.set(key, forKey: "mac_openfan.source")
        updateInterface()
    }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let value = Language(rawValue: raw) else { return }
        language = value
        fanMenu = makeMenu()
        statusItem?.menu = fanMenu
        updateInterface()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        request(["command": "status"]) { [weak self] value in
            guard let self else { return }
            self.refreshing = false
            self.status = value ?? ["mode": "offline"]
            self.updateInterface()
        }
    }

    private func send(_ command: [String: Any]) {
        request(command) { [weak self] _ in self?.refresh() }
    }

    private func request(_ object: [String: Any], completion: @escaping ([String: Any]?) -> Void) {
        socketQueue.async {
            do {
                let data = try JSONSerialization.data(withJSONObject: object)
                let response = try UnixSocketClient.request(path: self.socketPath, requestData: data)
                guard let value = try JSONSerialization.jsonObject(with: response) as? [String: Any] else {
                    throw SocketError.message("invalid response")
                }
                guard value["ok"] as? Bool == true else {
                    throw SocketError.message(value["error"] as? String ?? "command failed")
                }
                DispatchQueue.main.async { completion(value) }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    private func temperature(_ key: String) -> Double? {
        if let temps = status["display_temps_c"] as? [String: Any],
           let number = temps[key] as? NSNumber {
            return number.doubleValue
        }
        guard let control = status["control"] as? [String: Any],
              let temps = control["group_temps_c"] as? [String: Any],
              let number = temps[key] as? NSNumber else { return nil }
        return number.doubleValue
    }

    private func setMenuTitle(_ item: NSMenuItem?, _ title: String, _ checked: Bool) {
        item?.title = checked ? "\(title) ✓" : title
    }

    private func updateMenuChecks() {
        let mode = status["mode"] as? String
        setMenuTitle(autoMenuItem, L("auto"), mode == "auto")
        let fixedRPM = (status["fixed_rpm"] as? NSNumber)?.intValue
        for (rpm, item) in fixedMenuItems {
            setMenuTitle(item, "\(rpm) RPM", mode == "fixed" && fixedRPM == rpm)
        }
        for (key, item) in sourceMenuItems {
            setMenuTitle(item, L(key), source == key)
        }
        for (value, item) in languageMenuItems {
            setMenuTitle(item, value.nativeTitle, language == value)
        }
    }

    private func updateInterface() {
        updateMenuChecks()
        statusItem?.button?.title = temperatureTitle(temperature(source))
        guard let mode = status["mode"] as? String, mode != "offline" else {
            statusMenuItem?.title = L("offline")
            return
        }
        var rpm = 0
        if let fan = status["fan"] as? [String: Any],
           let number = fan["actual_rpm"] as? NSNumber {
            rpm = number.intValue
        }
        let label = mode == "fixed" ? L("fixedShort") : L("autoShort")
        statusMenuItem?.title = "\(label) · \(rpm) RPM"
    }

    private func temperatureTitle(_ value: Double?) -> String {
        let title = value.map { String(format: "%5.1f°", $0) } ?? " --.-°"
        return title.replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

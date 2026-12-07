import Foundation
import AppKit
import UniformTypeIdentifiers

/// 仅排查用：XSPACE_DEBUG_LOG=1 时把关键路径写到临时日志，默认完全关闭。
func viewerDebugLog(_ text: String) {
    guard ProcessInfo.processInfo.environment["XSPACE_DEBUG_LOG"] != nil else { return }
    let line = "\(String(format: "%.3f", Date().timeIntervalSince1970)) [main] \(text)\n"
    let path = "/tmp/xspace-viewer-debug.log"
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        handle.closeFile()
    } else {
        try? line.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

// MARK: - 看图助手设置（与主程序共享，助手每秒热加载）

struct ImageViewerSettings: Codable {
    var deleteShortcut: KeyShortcut
    var previousShortcut: KeyShortcut
    var nextShortcut: KeyShortcut
    /// 向左/向右翻转，执行后会把旋转结果直接写回原文件。
    var rotateLeftShortcut: KeyShortcut
    var rotateRightShortcut: KeyShortcut
    /// 固定像素比例缩放：默认 1/2/3/4 对应 25% / 75% / 100% / 200%。
    var zoom25Shortcut: KeyShortcut
    var zoom75Shortcut: KeyShortcut
    var zoom100Shortcut: KeyShortcut
    var zoom200Shortcut: KeyShortcut
    var wheelPaging: Bool
    var wheelReversed: Bool
    var middleClickFullscreen: Bool
    var wheelSensitivity: Double = 0.90
    /// 按住该修饰键滚动滚轮时缩放图片，默认 Command。
    var wheelZoomModifier: UInt = NSEvent.ModifierFlags.command.rawValue
    // 高级设置
    var thumbnailCacheEnabled: Bool = true
    var clearCacheOnQuit: Bool = false
    var displayUnit: Int = 0            // 0 = 像素, 1 = 点
    var scalingQuality: Int = 0         // 0 = 像素化（锐利）, 1 = 平滑, 2 = 高质量
    var hdrMode: Int = 0                // 0 = 自动, 1 = 开启, 2 = 关闭
    var windowFloating: Bool = true     // 看图窗口置顶于其它软件窗口之上
    var cacheClearToken: Int = 0

    enum CodingKeys: String, CodingKey {
        case deleteShortcut, previousShortcut, nextShortcut
        case rotateLeftShortcut, rotateRightShortcut
        case zoom25Shortcut, zoom75Shortcut, zoom100Shortcut, zoom200Shortcut
        case wheelPaging, wheelReversed, middleClickFullscreen, wheelSensitivity, wheelZoomModifier
        case thumbnailCacheEnabled, clearCacheOnQuit, displayUnit, scalingQuality, hdrMode, windowFloating, cacheClearToken
    }

    init(deleteShortcut: KeyShortcut,
         previousShortcut: KeyShortcut,
         nextShortcut: KeyShortcut,
         rotateLeftShortcut: KeyShortcut = ImageViewerSettings.defaultRotateLeft,
         rotateRightShortcut: KeyShortcut = ImageViewerSettings.defaultRotateRight,
         zoom25Shortcut: KeyShortcut = ImageViewerSettings.defaultZoom25,
         zoom75Shortcut: KeyShortcut = ImageViewerSettings.defaultZoom75,
         zoom100Shortcut: KeyShortcut = ImageViewerSettings.defaultZoom100,
         zoom200Shortcut: KeyShortcut = ImageViewerSettings.defaultZoom200,
         wheelPaging: Bool,
         wheelReversed: Bool,
         middleClickFullscreen: Bool,
         wheelSensitivity: Double = 0.90,
         wheelZoomModifier: UInt = NSEvent.ModifierFlags.command.rawValue,
         thumbnailCacheEnabled: Bool = true,
         clearCacheOnQuit: Bool = false,
         displayUnit: Int = 0,
         scalingQuality: Int = 0,
         hdrMode: Int = 0,
         cacheClearToken: Int = 0) {
        self.deleteShortcut = deleteShortcut
        self.previousShortcut = previousShortcut
        self.nextShortcut = nextShortcut
        self.rotateLeftShortcut = rotateLeftShortcut
        self.rotateRightShortcut = rotateRightShortcut
        self.zoom25Shortcut = zoom25Shortcut
        self.zoom75Shortcut = zoom75Shortcut
        self.zoom100Shortcut = zoom100Shortcut
        self.zoom200Shortcut = zoom200Shortcut
        self.wheelPaging = wheelPaging
        self.wheelReversed = wheelReversed
        self.middleClickFullscreen = middleClickFullscreen
        self.wheelSensitivity = wheelSensitivity
        self.wheelZoomModifier = wheelZoomModifier
        self.thumbnailCacheEnabled = thumbnailCacheEnabled
        self.clearCacheOnQuit = clearCacheOnQuit
        self.displayUnit = displayUnit
        self.scalingQuality = scalingQuality
        self.hdrMode = hdrMode
        self.cacheClearToken = cacheClearToken
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deleteShortcut = try c.decode(KeyShortcut.self, forKey: .deleteShortcut)
        previousShortcut = try c.decode(KeyShortcut.self, forKey: .previousShortcut)
        nextShortcut = try c.decode(KeyShortcut.self, forKey: .nextShortcut)
        rotateLeftShortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .rotateLeftShortcut) ?? Self.defaultRotateLeft
        rotateRightShortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .rotateRightShortcut) ?? Self.defaultRotateRight
        zoom25Shortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .zoom25Shortcut) ?? Self.defaultZoom25
        zoom75Shortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .zoom75Shortcut) ?? Self.defaultZoom75
        zoom100Shortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .zoom100Shortcut) ?? Self.defaultZoom100
        zoom200Shortcut = try c.decodeIfPresent(KeyShortcut.self, forKey: .zoom200Shortcut) ?? Self.defaultZoom200
        wheelPaging = try c.decode(Bool.self, forKey: .wheelPaging)
        wheelReversed = try c.decode(Bool.self, forKey: .wheelReversed)
        middleClickFullscreen = try c.decode(Bool.self, forKey: .middleClickFullscreen)
        wheelSensitivity = try c.decodeIfPresent(Double.self, forKey: .wheelSensitivity) ?? 0.90
        wheelZoomModifier = try c.decodeIfPresent(UInt.self, forKey: .wheelZoomModifier) ?? NSEvent.ModifierFlags.command.rawValue
        thumbnailCacheEnabled = try c.decodeIfPresent(Bool.self, forKey: .thumbnailCacheEnabled) ?? true
        clearCacheOnQuit = try c.decodeIfPresent(Bool.self, forKey: .clearCacheOnQuit) ?? false
        displayUnit = try c.decodeIfPresent(Int.self, forKey: .displayUnit) ?? 0
        scalingQuality = try c.decodeIfPresent(Int.self, forKey: .scalingQuality) ?? 0
        hdrMode = try c.decodeIfPresent(Int.self, forKey: .hdrMode) ?? 0
        windowFloating = try c.decodeIfPresent(Bool.self, forKey: .windowFloating) ?? true
        cacheClearToken = try c.decodeIfPresent(Int.self, forKey: .cacheClearToken) ?? 0
    }

    /// 翻转默认 ⌘← / ⌘→：方向直观且不与纯方向键翻页冲突。
    static let defaultRotateLeft = KeyShortcut(
        keyCode: 123,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "←"
    )
    static let defaultRotateRight = KeyShortcut(
        keyCode: 124,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "→"
    )

    /// 固定比例缩放默认用 1 / 2 / 3 / 4（无修饰键，看图窗口里没有输入框）。
    static let defaultZoom25 = KeyShortcut(keyCode: 18, modifiers: 0, keyTitle: "1")
    static let defaultZoom75 = KeyShortcut(keyCode: 19, modifiers: 0, keyTitle: "2")
    static let defaultZoom100 = KeyShortcut(keyCode: 20, modifiers: 0, keyTitle: "3")
    static let defaultZoom200 = KeyShortcut(keyCode: 21, modifiers: 0, keyTitle: "4")

    static let defaults = ImageViewerSettings(
        deleteShortcut: KeyShortcut(keyCode: 51, modifiers: 0, keyTitle: "⌫"),
        previousShortcut: KeyShortcut(keyCode: 123, modifiers: 0, keyTitle: "←"),
        nextShortcut: KeyShortcut(keyCode: 124, modifiers: 0, keyTitle: "→"),
        wheelPaging: true,
        wheelReversed: false,
        middleClickFullscreen: true
    )

    static var settingsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("XSpace", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("imageViewerSettings.json")
    }

    /// 旧版本录制时把方向键等写成私有区字符（显示为小方块），加载时按 keyCode 还原
    private static func readable(_ shortcut: KeyShortcut) -> KeyShortcut {
        let known: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 53: "Esc",
            117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        var result = shortcut
        if let name = known[shortcut.keyCode] {
            result.keyTitle = name
        } else if let scalar = shortcut.keyTitle.unicodeScalars.first,
                  scalar.value >= 0xF700 && scalar.value <= 0xF8FF {
            result.keyTitle = "键码\(shortcut.keyCode)"
        }
        return result
    }

    static var current: ImageViewerSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? JSONDecoder().decode(ImageViewerSettings.self, from: data) else {
            return .defaults
        }
        var fixed = decoded
        fixed.deleteShortcut = readable(decoded.deleteShortcut)
        fixed.previousShortcut = readable(decoded.previousShortcut)
        fixed.nextShortcut = readable(decoded.nextShortcut)
        fixed.rotateLeftShortcut = readable(decoded.rotateLeftShortcut)
        fixed.rotateRightShortcut = readable(decoded.rotateRightShortcut)
        return fixed
    }

    static var cacheStatsURL: URL {
        settingsURL.deletingLastPathComponent().appendingPathComponent("imageViewerCacheStats.json")
    }

    static func cacheStatsText() -> String {
        guard let data = try? Data(contentsOf: cacheStatsURL),
              let stats = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bytes = stats["bytes"] as? Int, let count = stats["count"] as? Int else {
            return "0B, 0张"
        }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return "\(formatter.string(fromByteCount: Int64(bytes))), \(count)张"
    }

    static func save(_ settings: ImageViewerSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: settingsURL, options: .atomic)
    }
}

// MARK: - 看图助手启动器

enum ImageViewer {
    /// 交由 LumaView 移植核心处理的格式
    static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "jpe", "gif", "heic", "heif", "webp",
        "tiff", "tif", "bmp", "ico", "pdf", "avif", "jxl"
    ]

    static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    @discardableResult
    static func open(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty,
              let helper = Bundle.main.url(forResource: "XSpaceImageViewer", withExtension: "app") else { return false }
        let executable = helper.appendingPathComponent("Contents/MacOS/XSpaceImageViewer")
        guard FileManager.default.fileExists(atPath: executable.path) else { return false }

        let live = ViewerInstanceRegistry.livePIDs()
        let allowMultiple = AppSettings.multiWindowViewer
        let reuse = !allowMultiple || live.count >= ViewerInstanceRegistry.maxInstances
        viewerDebugLog("open urls=\(urls.map(\.lastPathComponent)) live=\(live) allowMultiple=\(allowMultiple) reuse=\(reuse)")
        if reuse, let target = live.last {
            // 单窗口：让最后一个实例加载新图片，并收起之前遗留的多余实例。
            // 多窗口达上限：同样复用最后一个实例，避免超过 5 个窗口。
            viewerDebugLog("post open to target PID=\(target)")
            post(urls, to: target, notification: ViewerInstanceRegistry.openNotification)
            // 由当前前台的主程序主动把激活权交给看图助手：助手在后台时
            // AppKit 会推迟窗口重绘，表现为「双击后还是旧图，点一下窗口才刷新」。
            NSRunningApplication(processIdentifier: pid_t(target))?
                .activate(options: [.activateAllWindows])
            if !allowMultiple {
                for pid in live.dropLast() {
                    post([], to: pid, notification: ViewerInstanceRegistry.closeNotification)
                }
            }
            return true
        }
        return launchAndWaitForRegistration(urls, executable: executable)
    }

    /// 启动助手后等它完成注册再返回。连续快速双击时，若不等注册，
    /// 第二次 open 看不到刚启动的实例，单窗口模式下就会多开一个窗口；
    /// 而且助手在装好通知监听后才注册，等到注册即可保证后续通知不会丢。
    private static func launchAndWaitForRegistration(_ urls: [URL], executable: URL) -> Bool {
        let before = Set(ViewerInstanceRegistry.livePIDs())
        guard launch(urls, executable: executable) else { return false }
        let deadline = Date().addingTimeInterval(0.8)
        while Date() < deadline {
            let current = Set(ViewerInstanceRegistry.livePIDs())
            if !current.subtracting(before).isEmpty { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        // 注册文件暂时不可写也不要卡住用户，助手最终会自行注册。
        return true
    }

    private static func launch(_ urls: [URL], executable: URL) -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = urls.map(\.absoluteString)
        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }

    private static func post(_ urls: [URL], to pid: Int, notification: Notification.Name) {
        DistributedNotificationCenter.default().post(
            name: notification,
            object: nil,
            userInfo: ["targetPID": pid, "urls": urls.map(\.absoluteString)]
        )
    }
}

// MARK: - 可录制单键 / 组合键的控件

final class ViewerShortcutRecorder: NSView {
    var getShortcut: () -> KeyShortcut = { .defaultUndo }
    var setShortcut: (KeyShortcut) -> Void = { _ in }

    private let label = NSTextField(labelWithString: "")
    private var recording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        label.frame = NSRect(x: 10, y: 4, width: frameRect.width - 20, height: 18)
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.isEditable = false
        label.isSelectable = false
        addSubview(label)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { recording }

    override func mouseDown(with event: NSEvent) {
        recording = true
        window?.makeFirstResponder(self)
        refresh()
    }

    override func becomeFirstResponder() -> Bool {
        recording = true
        let ok = super.becomeFirstResponder()
        refresh()
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        recording = false
        refresh()
        return ok
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc 取消录制
            window?.makeFirstResponder(nil)
            return
        }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        // 方向键等会返回私有区字符，优先用可读名称
        let title = Self.keyTitle(for: event.keyCode)
            ?? (event.charactersIgnoringModifiers?.uppercased().first).map(String.init)
            ?? "?"
        setShortcut(KeyShortcut(keyCode: event.keyCode, modifiers: flags.rawValue, keyTitle: title))
        window?.makeFirstResponder(nil)
        refresh()
    }

    func refresh() {
        let active = window?.firstResponder === self
        label.stringValue = active ? L("按下按键…") : getShortcut().displayString
        layer?.borderColor = active ? NSColor.controlAccentColor.cgColor : NSColor.separatorColor.cgColor
    }

    private static func keyTitle(for code: UInt16) -> String? {
        let names: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: L("空格"), 51: "⌫", 53: "Esc",
            123: "←", 124: "→", 125: "↓", 126: "↑", 117: "⌦", 144: "F2"
        ]
        return names[code]
    }
}

// MARK: - 可录制的滚轮修饰键控件

final class ViewerModifierRecorder: NSControl {
    var getModifier: () -> UInt = { NSEvent.ModifierFlags.command.rawValue }
    var setModifier: (UInt) -> Void = { _ in }

    private let label = NSTextField(labelWithString: "")
    private var recording = false
    private var eventMonitor: Any?

    deinit {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        label.frame = NSRect(x: 8, y: 4, width: frameRect.width - 16, height: 18)
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.isEditable = false
        label.isSelectable = false
        addSubview(label)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { recording }

    override func mouseDown(with event: NSEvent) {
        startRecording()
    }

    override func becomeFirstResponder() -> Bool {
        recording = true
        let ok = super.becomeFirstResponder()
        refresh()
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if eventMonitor != nil {
            finishRecording()
        } else {
            recording = false
            refresh()
        }
        return ok
    }

    /// 修饰键单独按下时 AppKit 不会把 flagsChanged 派发给 NSView，
    /// 因此录制期间挂一个局部事件监听来捕获 ⌘ / ⌥ / ⌃ / ⇧。
    private func startRecording() {
        guard eventMonitor == nil else { return }
        recording = true
        window?.makeFirstResponder(self)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .flagsChanged {
                let flags = event.modifierFlags.intersection([.command, .option, .shift, .control]).rawValue
                if flags != 0 {
                    self.setModifier(flags)
                    self.finishRecording()
                    return nil
                }
            } else if event.keyCode == 53 {
                self.finishRecording()
                return nil
            }
            return event
        }
        refresh()
    }

    private func finishRecording() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        recording = false
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
        refresh()
    }

    func refresh() {
        let active = window?.firstResponder === self
        label.stringValue = active ? L("按下修饰键…") : Self.title(for: getModifier())
        layer?.borderColor = active ? NSColor.controlAccentColor.cgColor : NSColor.separatorColor.cgColor
    }

    static func title(for flags: UInt) -> String {
        let items: [(UInt, String, String)] = [
            (NSEvent.ModifierFlags.command.rawValue, "Command", "⌘"),
            (NSEvent.ModifierFlags.option.rawValue, "Option", "⌥"),
            (NSEvent.ModifierFlags.control.rawValue, "Control", "⌃"),
            (NSEvent.ModifierFlags.shift.rawValue, "Shift", "⇧")
        ]
        let names = items.compactMap { flag, name, symbol -> String? in
            flags & flag == 0 ? nil : "\(name) (\(symbol))"
        }
        return names.isEmpty ? L("未设置") : names.joined(separator: " + ")
    }
}

// MARK: - 偏好设置「看图」页

extension AppDelegate {
    private func viewerLabel(_ title: String, frame: NSRect, alignment: NSTextAlignment = .left) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.frame = frame
        label.alignment = alignment
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = .labelColor
        label.isSelectable = false
        return label
    }

    func imageViewerTabItem() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "imageViewer")
        item.label = L("看图")
        // 内容比可视区略高：放进滚动视图，卡片之间保持统一 12pt 间距，不压缩行距。
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 610))
        let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let cardX: CGFloat = 8
        let cardW: CGFloat = 528
        let labelX: CGFloat = 34
        let labelW: CGFloat = 76
        let rowLabelX: CGFloat = 118

        // MARK: 文件关联
        content.addSubview(SettingCardView(frame: NSRect(x: cardX, y: 522, width: cardW, height: 76)))
        let assocTitle = viewerLabel(L("文件关联"), frame: NSRect(x: labelX, y: 570, width: labelW, height: 20), alignment: .right)
        assocTitle.font = titleFont
        content.addSubview(assocTitle)
        let assocDesc = viewerLabel(L("将 XSpace 设为常见图片格式的默认打开方式，双击即可看图。"),
                                    frame: NSRect(x: rowLabelX, y: 570, width: 400, height: 20))
        assocDesc.font = NSFont.systemFont(ofSize: 11)
        assocDesc.textColor = NSColor.secondaryLabelColor
        content.addSubview(assocDesc)
        let setDefault = NSButton(title: L("设为默认看图软件"), target: self, action: #selector(setAsDefaultImageViewer))
        setDefault.frame = NSRect(x: rowLabelX, y: 534, width: 160, height: 28)
        setDefault.bezelStyle = .rounded
        content.addSubview(setDefault)

        // MARK: 快捷键
        content.addSubview(SettingCardView(frame: NSRect(x: cardX, y: 360, width: cardW, height: 146)))
        let shortcutTitle = viewerLabel(L("快捷键"), frame: NSRect(x: labelX, y: 480, width: labelW, height: 20), alignment: .right)
        shortcutTitle.font = titleFont
        content.addSubview(shortcutTitle)

        let defaults = ImageViewerSettings.current
        // 左列：文件操作；右列：翻转（执行后会把旋转结果写回原文件）。
        let leftColumnX: CGFloat = rowLabelX
        let rightColumnX: CGFloat = 330
        let rows: [(String, CGFloat, CGFloat, CGFloat, KeyShortcut, (inout ImageViewerSettings, KeyShortcut) -> Void)] = [
            (L("移到废纸篓"), leftColumnX, 452, 196, defaults.deleteShortcut, { $0.deleteShortcut = $1 }),
            (L("上一张"), leftColumnX, 426, 196, defaults.previousShortcut, { $0.previousShortcut = $1 }),
            (L("下一张"), leftColumnX, 400, 196, defaults.nextShortcut, { $0.nextShortcut = $1 }),
            (L("向左翻转"), rightColumnX, 452, 408, defaults.rotateLeftShortcut, { $0.rotateLeftShortcut = $1 }),
            (L("向右翻转"), rightColumnX, 426, 408, defaults.rotateRightShortcut, { $0.rotateRightShortcut = $1 })
        ]
        for (name, x, y, recorderX, initial, apply) in rows {
            content.addSubview(viewerLabel(name, frame: NSRect(x: x, y: y, width: 74, height: 20)))
            let recorder = ViewerShortcutRecorder(frame: NSRect(x: recorderX, y: y - 3, width: 106, height: 26))
            recorder.getShortcut = { initial }
            recorder.setShortcut = { shortcut in
                var settings = ImageViewerSettings.current
                apply(&settings, shortcut)
                ImageViewerSettings.save(settings)
                recorder.getShortcut = { shortcut }
                recorder.refresh()
            }
            recorder.refresh()
            content.addSubview(recorder)
        }
        let rotateHint = viewerLabel(L("翻转快捷键会把结果直接保存到原文件"),
                                     frame: NSRect(x: rightColumnX, y: 400, width: 200, height: 20))
        rotateHint.font = NSFont.systemFont(ofSize: 10)
        rotateHint.textColor = NSColor.tertiaryLabelColor
        content.addSubview(rotateHint)

        // 固定比例缩放：默认 1 / 2 / 3 / 4 对应 25% / 75% / 100% / 200%，
        // 按实际像素比例设置，不受当前窗口适配比例影响。
        content.addSubview(viewerLabel(L("缩放"), frame: NSRect(x: leftColumnX, y: 374, width: 44, height: 20)))
        let zoomRows: [(String, KeyShortcut, (inout ImageViewerSettings, KeyShortcut) -> Void)] = [
            ("25%", defaults.zoom25Shortcut, { $0.zoom25Shortcut = $1 }),
            ("75%", defaults.zoom75Shortcut, { $0.zoom75Shortcut = $1 }),
            ("100%", defaults.zoom100Shortcut, { $0.zoom100Shortcut = $1 }),
            ("200%", defaults.zoom200Shortcut, { $0.zoom200Shortcut = $1 })
        ]
        var zoomX: CGFloat = leftColumnX + 44
        for (percent, initial, apply) in zoomRows {
            let recorder = ViewerShortcutRecorder(frame: NSRect(x: zoomX, y: 371, width: 40, height: 26))
            recorder.getShortcut = { initial }
            recorder.setShortcut = { shortcut in
                var settings = ImageViewerSettings.current
                apply(&settings, shortcut)
                ImageViewerSettings.save(settings)
                recorder.getShortcut = { shortcut }
                recorder.refresh()
            }
            recorder.refresh()
            content.addSubview(recorder)
            let percentLabel = viewerLabel(percent, frame: NSRect(x: zoomX + 44, y: 377, width: 36, height: 18))
            percentLabel.font = NSFont.systemFont(ofSize: 11)
            percentLabel.textColor = NSColor.secondaryLabelColor
            content.addSubview(percentLabel)
            zoomX += 86
        }

        // MARK: 鼠标
        content.addSubview(SettingCardView(frame: NSRect(x: cardX, y: 132, width: cardW, height: 216)))
        let mouseTitle = viewerLabel(L("鼠标"), frame: NSRect(x: labelX, y: 322, width: labelW, height: 20), alignment: .right)
        mouseTitle.font = titleFont
        content.addSubview(mouseTitle)

        let settings = ImageViewerSettings.current
        func switchButton(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat, action: Selector, on: Bool) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            button.frame = NSRect(x: x, y: y, width: width, height: 20)
            button.setButtonType(.switch)
            button.state = on ? .on : .off
            content.addSubview(button)
            return button
        }
        _ = switchButton(L("滚轮翻页（向下 = 下一张）"), x: rowLabelX, y: 296, width: 240, action: #selector(toggleViewerWheelPaging(_:)), on: settings.wheelPaging)
        _ = switchButton(L("反转滚轮方向"), x: rowLabelX, y: 268, width: 240, action: #selector(toggleViewerWheelReverse(_:)), on: settings.wheelReversed)
        _ = switchButton(L("鼠标中键切换全屏"), x: rowLabelX, y: 240, width: 240, action: #selector(toggleViewerMiddleClick(_:)), on: settings.middleClickFullscreen)

        content.addSubview(viewerLabel(L("翻页灵敏度"), frame: NSRect(x: rowLabelX, y: 212, width: 76, height: 20)))
        let sensitivity = NSSlider(value: settings.wheelSensitivity, minValue: 0, maxValue: 1,
                                   target: self, action: #selector(changeViewerWheelSensitivity(_:)))
        sensitivity.frame = NSRect(x: 196, y: 208, width: 200, height: 20)
        sensitivity.isContinuous = true
        content.addSubview(sensitivity)
        let sensitivityValue = viewerLabel("\(Int(settings.wheelSensitivity * 100))%",
                                           frame: NSRect(x: 402, y: 212, width: 50, height: 20), alignment: .right)
        sensitivityValue.tag = 902
        sensitivityValue.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        sensitivityValue.textColor = NSColor.secondaryLabelColor
        content.addSubview(sensitivityValue)

        content.addSubview(viewerLabel(L("滚轮缩放修饰键"), frame: NSRect(x: rowLabelX, y: 184, width: 96, height: 20)))
        var modifierValue = settings.wheelZoomModifier
        let modifierRecorder = ViewerModifierRecorder(frame: NSRect(x: 220, y: 180, width: 220, height: 26))
        modifierRecorder.tag = 905
        modifierRecorder.getModifier = { modifierValue }
        modifierRecorder.setModifier = { flags in
            modifierValue = flags
            var latest = ImageViewerSettings.current
            latest.wheelZoomModifier = flags
            ImageViewerSettings.save(latest)
            modifierRecorder.refresh()
        }
        modifierRecorder.refresh()
        content.addSubview(modifierRecorder)

        let modifierHint = viewerLabel(L("点击方框按下 ⌘ / ⌥ / ⌃ / ⇧ 更换；按住滚轮 5%–300% 缩放"),
                                       frame: NSRect(x: 220, y: 166, width: 300, height: 14))
        modifierHint.font = NSFont.systemFont(ofSize: 10)
        modifierHint.textColor = NSColor.tertiaryLabelColor
        content.addSubview(modifierHint)

        let resetModifier = NSButton(title: L("恢复默认快捷键"), target: self,
                                     action: #selector(resetViewerWheelZoomModifier(_:)))
        resetModifier.frame = NSRect(x: rowLabelX, y: 138, width: 130, height: 24)
        resetModifier.bezelStyle = .rounded
        content.addSubview(resetModifier)

        // MARK: 高级
        content.addSubview(SettingCardView(frame: NSRect(x: cardX, y: 12, width: cardW, height: 108)))
        let advancedTitle = viewerLabel(L("高级"), frame: NSRect(x: labelX, y: 94, width: labelW, height: 20), alignment: .right)
        advancedTitle.font = titleFont
        content.addSubview(advancedTitle)

        _ = switchButton(L("缩略图缓存"), x: rowLabelX, y: 94, width: 110,
                         action: #selector(toggleViewerThumbnailCache(_:)), on: settings.thumbnailCacheEnabled)
        let cacheStats = viewerLabel(ImageViewerSettings.cacheStatsText(), frame: NSRect(x: 206, y: 66, width: 140, height: 20))
        cacheStats.font = NSFont.systemFont(ofSize: 11)
        cacheStats.textColor = NSColor.secondaryLabelColor
        cacheStats.tag = 903
        content.addSubview(cacheStats)

        let floating = NSButton(checkboxWithTitle: L("窗口置顶"), target: self, action: #selector(toggleViewerFloatingCheckbox(_:)))
        floating.frame = NSRect(x: 236, y: 94, width: 120, height: 22)
        floating.state = settings.windowFloating ? .on : .off
        floating.toolTip = L("勾选后看图窗口浮在其它软件窗口之上")
        content.addSubview(floating)

        let multiWindow = NSButton(checkboxWithTitle: L("多窗口"), target: self, action: #selector(toggleViewerMultiWindowCheckbox(_:)))
        multiWindow.frame = NSRect(x: 366, y: 94, width: 110, height: 22)
        multiWindow.state = AppSettings.multiWindowViewer ? .on : .off
        multiWindow.toolTip = L("勾选后可同时打开最多 5 个看图窗口")
        content.addSubview(multiWindow)

        let clearButton = NSButton(title: L("清除"), target: self, action: #selector(clearViewerCache(_:)))
        clearButton.frame = NSRect(x: rowLabelX, y: 62, width: 78, height: 26)
        clearButton.bezelStyle = .rounded
        content.addSubview(clearButton)

        let cacheNote = viewerLabel(L("缓存仅保存在内存中，不会写入磁盘。"),
                                   frame: NSRect(x: rowLabelX, y: 46, width: 300, height: 14))
        cacheNote.font = NSFont.systemFont(ofSize: 10)
        cacheNote.textColor = NSColor.tertiaryLabelColor
        content.addSubview(cacheNote)

        item.view = content
        return item
    }

    @objc private func toggleViewerWheelPaging(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.wheelPaging = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func toggleViewerWheelReverse(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.wheelReversed = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func toggleViewerMiddleClick(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.middleClickFullscreen = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func changeViewerWheelSensitivity(_ sender: NSSlider) {
        let value = min(1, max(0, sender.doubleValue))
        var settings = ImageViewerSettings.current
        settings.wheelSensitivity = value
        ImageViewerSettings.save(settings)
        if let label = sender.superview?.viewWithTag(902) as? NSTextField {
            label.stringValue = "\(Int(value * 100))%"
        }
    }

    @objc private func resetViewerWheelZoomModifier(_ sender: NSButton) {
        let defaultValue = NSEvent.ModifierFlags.command.rawValue
        var settings = ImageViewerSettings.current
        settings.wheelZoomModifier = defaultValue
        ImageViewerSettings.save(settings)
        if let recorder = sender.superview?.viewWithTag(905) as? ViewerModifierRecorder {
            recorder.getModifier = { defaultValue }
            recorder.refresh()
        }
    }

    @objc private func toggleViewerMultiWindowCheckbox(_ sender: NSButton) {
        AppSettings.multiWindowViewer = sender.state == .on
    }

    @objc private func toggleViewerFloatingCheckbox(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.windowFloating = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func toggleViewerThumbnailCache(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.thumbnailCacheEnabled = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func toggleViewerClearCacheOnQuit(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.clearCacheOnQuit = sender.state == .on
        ImageViewerSettings.save(settings)
    }

    @objc private func clearViewerCache(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.cacheClearToken += 1
        ImageViewerSettings.save(settings)
        if let label = sender.superview?.viewWithTag(903) as? NSTextField {
            label.stringValue = "0B, 0张"
        }
    }

    @objc private func changeViewerDisplayUnit(_ sender: NSButton) {
        var settings = ImageViewerSettings.current
        settings.displayUnit = sender.tag
        ImageViewerSettings.save(settings)
    }

    @objc private func changeViewerScalingQuality(_ sender: NSPopUpButton) {
        var settings = ImageViewerSettings.current
        settings.scalingQuality = sender.indexOfSelectedItem
        ImageViewerSettings.save(settings)
    }

    @objc private func changeViewerHDRMode(_ sender: NSPopUpButton) {
        var settings = ImageViewerSettings.current
        settings.hdrMode = sender.indexOfSelectedItem
        ImageViewerSettings.save(settings)
    }

    /// 把 XSpace 设为常见图片格式的默认打开方式。双击图片后由主程序转交内嵌看图助手。
    @objc private func setAsDefaultImageViewer() {
        let appURL = Bundle.main.bundleURL
        let identifiers = [
            "public.jpeg", "public.png", "public.heic", "public.heif", "public.tiff",
            "com.compuserve.gif", "com.microsoft.bmp", "org.webmproject.webp",
            "public.avif", "public.svg-image", "com.microsoft.ico", "public.jpeg-2000",
            "public.camera-raw-image"
        ]
        var success = 0
        for id in identifiers {
            guard let type = UTType(id) else { continue }
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
            success += 1
        }
        let alert = NSAlert()
        alert.messageText = success > 0 ? L("已设置默认应用") : L("设置失败")
        alert.informativeText = success > 0
            ? L("已将 XSpace 设为 \(success) 种图片格式的默认打开方式。")
            : L("系统拒绝了设置请求，你也可以在访达中右键图片 →「打开方式」手动选择 XSpace。")
        alert.alertStyle = success > 0 ? .informational : .warning
        alert.runModal()
    }
}

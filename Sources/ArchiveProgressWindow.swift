import AppKit

// MARK: - 压缩 / 解压进度窗口

/// 自绘细进度条（与复制进度窗口风格一致）
private final class ArchiveBar: NSView {
    var fraction: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let height = bounds.height
        let radius = height / 2
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0 else { return }
        let width = max(bounds.width * clamped, height)
        let fillRect = NSRect(x: 0, y: 0, width: min(width, bounds.width), height: height)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// Esc 等同取消
private final class ArchiveProgressWindow: NSWindow {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// 压缩（解压）时的进度窗口：百分比 + 进度条 + 当前处理项 + 最小化 / 取消。
/// 任务在主线程之外执行，窗口完成即自行关闭；点「最小化」后只收起窗口，
/// 焦点还给调用方，主界面可以照常操作，结果改在状态栏提示。
final class ArchiveProgressWindowController: NSWindowController, NSWindowDelegate {
    enum Mode {
        case compress, extract
    }

    private let mode: Mode
    private let subject: String
    private let itemCount: Int

    private let titleLabel = NSTextField(labelWithString: "")
    private let subjectLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: "")
    private let bar = ArchiveBar()
    private let detailLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton()
    private let minimizeButton = NSButton()

    private weak var callerWindow: NSWindow?
    private var onCancel: (() -> Void)?
    private var onMinimize: (() -> Void)?
    private var isFinished = false
    private var closed = false
    private(set) var isMinimized = false

    init(mode: Mode = .compress, subject: String, itemCount: Int) {
        self.mode = mode
        self.subject = subject
        self.itemCount = itemCount

        // 可最小化但不可点红叉关闭：结束流程只有「完成自动关」和「取消」两种。
        let window = ArchiveProgressWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200),
                                           styleMask: [.titled, .miniaturizable],
                                           backing: .buffered, defer: false)
        window.title = L(mode == .compress ? "正在压缩" : "正在解压")
        window.isReleasedWhenClosed = false
        window.level = AppSettings.archiveWindowFloating ? .floating : .normal
        super.init(window: window)
        window.delegate = self
        window.onEscape = { [weak self] in
            guard let self else { return }
            if self.isFinished { self.closeProgress() } else { self.requestCancel() }
        }
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setCancelHandler(_ handler: @escaping () -> Void) {
        onCancel = handler
    }

    func setMinimizeHandler(_ handler: @escaping () -> Void) {
        onMinimize = handler
    }

    func show() {
        guard let window else { return }
        callerWindow = NSApp.mainWindow
        if let screen = NSApp.keyWindow?.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                          y: visible.midY - window.frame.height / 2))
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// 进度回调：fraction 0...1；detail 为当前文件（可为空）
    func update(fraction: Double, detail: String? = nil) {
        let apply = { [weak self] in
            guard let self, !self.isFinished, !self.closed else { return }
            let clamped = min(max(fraction, 0), 1)
            self.bar.fraction = CGFloat(clamped)
            self.percentLabel.stringValue = "\(Int((clamped * 100).rounded()))%"
            if let detail, !detail.isEmpty { self.detailLabel.stringValue = detail }
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    /// 结束：成功 / 失败 / 取消都立即关闭窗口，不用停留显示「完成」
    func finish(success: Bool, message: String? = nil) {
        let apply = { [weak self] in
            guard let self, !self.closed else { return }
            self.isFinished = true
            if success {
                self.bar.fraction = 1
                self.percentLabel.stringValue = "100%"
                self.titleLabel.stringValue = L(self.mode == .compress ? "压缩完成" : "解压完成")
                self.detailLabel.stringValue = message ?? L("共 \(self.itemCount) 个项目")
            }
            self.closeProgress()
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    func closeProgress() {
        guard !closed else { return }
        closed = true
        onCancel = nil
        onMinimize = nil
        window?.orderOut(nil)
        window?.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !isFinished { requestCancel() }
        return true
    }

    private func requestCancel() {
        guard !isFinished, !closed else { return }
        isFinished = true
        titleLabel.stringValue = L("正在取消…")
        percentLabel.stringValue = ""
        detailLabel.stringValue = L("正在清理未完成的文件…")
        cancelButton.isEnabled = false
        minimizeButton.isEnabled = false
        onCancel?()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            self?.closeProgress()
        }
    }

    /// 最小化：收起进度窗口并把键盘焦点还给调用方窗口，后台任务继续跑。
    /// 用 orderOut 而不是 Dock 最小化，避免浮动层级窗口在 Dock 留下缩略图。
    private func minimizeToBackground() {
        guard !closed, !isMinimized else { return }
        isMinimized = true
        onMinimize?()
        window?.orderOut(nil)
        if let callerWindow, callerWindow !== window {
            callerWindow.makeKeyAndOrderFront(nil)
        } else if let main = NSApp.mainWindow, main !== window {
            main.makeKeyAndOrderFront(nil)
        }
    }

    private func buildUI() {
        guard let root = window?.contentView else { return }

        titleLabel.stringValue = L(mode == .compress ? "正在压缩" : "正在解压")
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.frame = NSRect(x: 24, y: 154, width: 300, height: 20)
        root.addSubview(titleLabel)

        subjectLabel.stringValue = subject
        subjectLabel.font = .systemFont(ofSize: 11)
        subjectLabel.textColor = .secondaryLabelColor
        subjectLabel.lineBreakMode = .byTruncatingMiddle
        subjectLabel.frame = NSRect(x: 24, y: 134, width: 300, height: 16)
        root.addSubview(subjectLabel)

        percentLabel.stringValue = "0%"
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        percentLabel.alignment = .right
        percentLabel.frame = NSRect(x: 336, y: 144, width: 100, height: 26)
        root.addSubview(percentLabel)

        bar.frame = NSRect(x: 24, y: 114, width: 412, height: 8)
        root.addSubview(bar)

        detailLabel.stringValue = L(mode == .compress ? "正在准备…" : "正在读取压缩包…")
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.frame = NSRect(x: 24, y: 88, width: 412, height: 16)
        root.addSubview(detailLabel)

        let separator = NSBox()
        separator.boxType = .separator
        separator.frame = NSRect(x: 24, y: 76, width: 412, height: 1)
        root.addSubview(separator)

        cancelButton.title = L("取消")
        cancelButton.bezelStyle = .rounded
        cancelButton.font = .systemFont(ofSize: 11)
        cancelButton.frame = NSRect(x: 272, y: 24, width: 70, height: 28)
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)
        cancelButton.keyEquivalent = "\u{1B}"
        cancelButton.keyEquivalentModifierMask = []
        root.addSubview(cancelButton)

        minimizeButton.title = L("最小化")
        minimizeButton.bezelStyle = .rounded
        minimizeButton.font = .systemFont(ofSize: 11)
        minimizeButton.frame = NSRect(x: 350, y: 24, width: 86, height: 28)
        minimizeButton.target = self
        minimizeButton.action = #selector(minimizeTapped)
        root.addSubview(minimizeButton)
    }

    @objc private func cancelTapped() {
        if isFinished { closeProgress() } else { requestCancel() }
    }

    @objc private func minimizeTapped() { minimizeToBackground() }
}

import AppKit

// MARK: - 删除文件夹进度

/// 与压缩进度条保持一致的细进度条
private final class DeleteBar: NSView {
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

private final class DeleteProgressWindow: NSWindow {
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// 后台删除的取消标志：UI 线程置位，删除线程逐项检查
final class DeleteCancellation {
    private let lock = NSLock()
    private var flag = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }

    func cancel() {
        lock.lock()
        flag = true
        lock.unlock()
    }
}

/// 删除时的进度窗口：百分比 + 进度条 + 当前处理项 + 取消 / 隐藏到后台。
/// 完成或取消即自行关闭；「隐藏到后台」只隐藏窗口，删除继续在主界面之外进行。
final class DeleteProgressWindowController: NSWindowController {
    private let subjectLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: "0%")
    private let bar = DeleteBar()
    private let detailLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton()
    private let hideButton = NSButton()
    private var closed = false
    private(set) var isHidden = false

    var onCancel: (() -> Void)?
    var onHide: (() -> Void)?

    init(subject: String) {
        let window = DeleteProgressWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 190),
                                          styleMask: [.titled],
                                          backing: .buffered, defer: false)
        window.title = L("正在删除")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.onEscape = { [weak self] in self?.requestCancel() }
        buildUI(subject: subject)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        guard let window else { return }
        if let screen = NSApp.keyWindow?.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                          y: visible.midY - window.frame.height / 2))
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// 进度回调：fraction 0...1，detail 为当前处理项
    func update(fraction: Double, detail: String) {
        let apply = { [weak self] in
            guard let self, !self.closed else { return }
            let clamped = min(max(fraction, 0), 1)
            self.bar.fraction = CGFloat(clamped)
            self.percentLabel.stringValue = "\(Int((clamped * 100).rounded()))%"
            self.detailLabel.stringValue = detail
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    /// 删除结束：进度条直接消失，不再停留显示「完成」
    func finish() {
        let apply = { [weak self] in
            guard let self else { return }
            self.closeProgress()
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    private func closeProgress() {
        guard !closed else { return }
        closed = true
        onCancel = nil
        onHide = nil
        window?.orderOut(nil)
        window?.close()
    }

    private func requestCancel() {
        guard !closed else { return }
        onCancel?()
        finish()
    }

    private func hideToBackground() {
        guard !closed, !isHidden else { return }
        isHidden = true
        onHide?()
        window?.orderOut(nil)
        // 把键盘焦点还给主窗口，之后可以照常操作文件列表
        if let main = NSApp.mainWindow, let progressWindow = window, main !== progressWindow {
            main.makeKeyAndOrderFront(nil)
        }
    }

    private func buildUI(subject: String) {
        guard let root = window?.contentView else { return }

        let titleLabel = NSTextField(labelWithString: L("正在删除"))
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.frame = NSRect(x: 24, y: 148, width: 300, height: 20)
        root.addSubview(titleLabel)

        subjectLabel.stringValue = subject
        subjectLabel.font = .systemFont(ofSize: 11)
        subjectLabel.textColor = .secondaryLabelColor
        subjectLabel.lineBreakMode = .byTruncatingMiddle
        subjectLabel.frame = NSRect(x: 24, y: 128, width: 300, height: 16)
        root.addSubview(subjectLabel)

        percentLabel.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        percentLabel.alignment = .right
        percentLabel.frame = NSRect(x: 336, y: 138, width: 100, height: 26)
        root.addSubview(percentLabel)

        bar.frame = NSRect(x: 24, y: 106, width: 412, height: 8)
        root.addSubview(bar)

        detailLabel.stringValue = L("正在准备…")
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.frame = NSRect(x: 24, y: 78, width: 412, height: 16)
        root.addSubview(detailLabel)

        let separator = NSBox()
        separator.boxType = .separator
        separator.frame = NSRect(x: 24, y: 64, width: 412, height: 1)
        root.addSubview(separator)

        cancelButton.title = L("取消")
        cancelButton.bezelStyle = .rounded
        cancelButton.font = .systemFont(ofSize: 11)
        cancelButton.frame = NSRect(x: 272, y: 24, width: 70, height: 28)
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)
        root.addSubview(cancelButton)

        hideButton.title = L("隐藏到后台")
        hideButton.bezelStyle = .rounded
        hideButton.font = .systemFont(ofSize: 11)
        hideButton.frame = NSRect(x: 350, y: 24, width: 86, height: 28)
        hideButton.target = self
        hideButton.action = #selector(hideTapped)
        root.addSubview(hideButton)
    }

    @objc private func cancelTapped() { requestCancel() }
    @objc private func hideTapped() { hideToBackground() }
}

// MARK: - 后台删除

enum FileDeleter {
    /// 递归收集待删除条目，按路径深度降序删除，保证子项先于父目录。
    /// 全部工作都在后台线程完成，进度通过回调送到主线程。
    static func permanentlyDelete(_ urls: [URL],
                                  cancellation: DeleteCancellation? = nil,
                                  progress: @escaping (Double, String) -> Void,
                                  completion: @escaping (Int, Bool, [String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let plan = deletionPlan(for: urls)
            let total = plan.count
            guard total > 0 else {
                completion(0, false, [])
                return
            }
            var failures: [String] = []
            var removed = 0
            for (index, item) in plan.enumerated() {
                if cancellation?.isCancelled == true { break }
                do {
                    try FileManager.default.removeItem(at: item.url)
                    removed += 1
                } catch {
                    failures.append("\(item.display)：\(error.localizedDescription)")
                }
                progress(Double(index + 1) / Double(total), "\(index + 1) / \(total)  \(item.display)")
            }
            completion(removed, cancellation?.isCancelled ?? false, failures)
        }
    }

    private static func deletionPlan(for urls: [URL]) -> [(url: URL, display: String)] {
        let fm = FileManager.default
        var plan: [(URL, String)] = []
        for root in urls {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue,
               let subpaths = try? fm.subpathsOfDirectory(atPath: root.path) {
                for sub in subpaths {
                    plan.append((root.appendingPathComponent(sub), "\(root.lastPathComponent)/\(sub)"))
                }
            }
            // 根目录（或单个文件）最后处理
            plan.append((root, root.lastPathComponent))
        }
        plan.sort { $0.0.pathComponents.count > $1.0.pathComponents.count }
        return plan
    }
}

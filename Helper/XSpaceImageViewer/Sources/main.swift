import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

/// 仅排查用：XSPACE_DEBUG_LOG=1 时把关键路径写到临时日志，默认完全关闭。
func helperDebugLog(_ text: String) {
    guard ProcessInfo.processInfo.environment["XSPACE_DEBUG_LOG"] != nil else { return }
    let line = "\(String(format: "%.3f", Date().timeIntervalSince1970)) [helper] \(text)\n"
    let path = "/tmp/xspace-viewer-debug.log"
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        handle.closeFile()
    } else {
        try? line.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

// MARK: - 与 XSpace 主程序共享的设置

struct ViewerKeyShortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyTitle: String

    func matches(_ event: NSEvent) -> Bool {
        let mask: NSEvent.ModifierFlags = [.command, .option, .shift, .control]
        return event.keyCode == keyCode
            && event.modifierFlags.intersection(mask).rawValue == (modifiers & mask.rawValue)
    }
}

struct ViewerSettings: Codable, Equatable {
    var deleteShortcut: ViewerKeyShortcut
    var previousShortcut: ViewerKeyShortcut
    var nextShortcut: ViewerKeyShortcut
    /// 向左/向右翻转，触发后直接把结果写回原文件。
    var rotateLeftShortcut: ViewerKeyShortcut
    var rotateRightShortcut: ViewerKeyShortcut
    /// 固定像素比例缩放：默认 1/2/3/4 → 25% / 75% / 100% / 200%。
    var zoom25Shortcut: ViewerKeyShortcut
    var zoom75Shortcut: ViewerKeyShortcut
    var zoom100Shortcut: ViewerKeyShortcut
    var zoom200Shortcut: ViewerKeyShortcut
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
    var cacheClearToken: Int = 0        // 设置页点击「清除」时递增

    enum CodingKeys: String, CodingKey {
        case deleteShortcut, previousShortcut, nextShortcut
        case rotateLeftShortcut, rotateRightShortcut
        case zoom25Shortcut, zoom75Shortcut, zoom100Shortcut, zoom200Shortcut
        case wheelPaging, wheelReversed, middleClickFullscreen, wheelSensitivity, wheelZoomModifier
        case thumbnailCacheEnabled, clearCacheOnQuit, displayUnit, scalingQuality, hdrMode, windowFloating, cacheClearToken
    }

    init(deleteShortcut: ViewerKeyShortcut,
         previousShortcut: ViewerKeyShortcut,
         nextShortcut: ViewerKeyShortcut,
         rotateLeftShortcut: ViewerKeyShortcut = ViewerSettings.defaultRotateLeft,
         rotateRightShortcut: ViewerKeyShortcut = ViewerSettings.defaultRotateRight,
         zoom25Shortcut: ViewerKeyShortcut = ViewerSettings.defaultZoom25,
         zoom75Shortcut: ViewerKeyShortcut = ViewerSettings.defaultZoom75,
         zoom100Shortcut: ViewerKeyShortcut = ViewerSettings.defaultZoom100,
         zoom200Shortcut: ViewerKeyShortcut = ViewerSettings.defaultZoom200,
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
        deleteShortcut = try c.decode(ViewerKeyShortcut.self, forKey: .deleteShortcut)
        previousShortcut = try c.decode(ViewerKeyShortcut.self, forKey: .previousShortcut)
        nextShortcut = try c.decode(ViewerKeyShortcut.self, forKey: .nextShortcut)
        rotateLeftShortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .rotateLeftShortcut) ?? Self.defaultRotateLeft
        rotateRightShortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .rotateRightShortcut) ?? Self.defaultRotateRight
        zoom25Shortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .zoom25Shortcut) ?? Self.defaultZoom25
        zoom75Shortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .zoom75Shortcut) ?? Self.defaultZoom75
        zoom100Shortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .zoom100Shortcut) ?? Self.defaultZoom100
        zoom200Shortcut = try c.decodeIfPresent(ViewerKeyShortcut.self, forKey: .zoom200Shortcut) ?? Self.defaultZoom200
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

    /// 与主程序偏好设置里的默认值保持一致：⌘← / ⌘→。
    static let defaultRotateLeft = ViewerKeyShortcut(
        keyCode: 123,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "←"
    )
    static let defaultRotateRight = ViewerKeyShortcut(
        keyCode: 124,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "→"
    )

    /// 与主程序设置页保持一致：1 / 2 / 3 / 4 对应 25% / 75% / 100% / 200%。
    static let defaultZoom25 = ViewerKeyShortcut(keyCode: 18, modifiers: 0, keyTitle: "1")
    static let defaultZoom75 = ViewerKeyShortcut(keyCode: 19, modifiers: 0, keyTitle: "2")
    static let defaultZoom100 = ViewerKeyShortcut(keyCode: 20, modifiers: 0, keyTitle: "3")
    static let defaultZoom200 = ViewerKeyShortcut(keyCode: 21, modifiers: 0, keyTitle: "4")

    static let defaults = ViewerSettings(
        deleteShortcut: ViewerKeyShortcut(keyCode: 51, modifiers: 0, keyTitle: "⌫"),
        previousShortcut: ViewerKeyShortcut(keyCode: 123, modifiers: 0, keyTitle: "←"),
        nextShortcut: ViewerKeyShortcut(keyCode: 124, modifiers: 0, keyTitle: "→"),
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

    static func load() -> ViewerSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? JSONDecoder().decode(ViewerSettings.self, from: data) else {
            return .defaults
        }
        return decoded
    }
}

// MARK: - ImageBrowserStore 所需的最小本地化适配

struct L10n {
    func text(_ key: String, _ arguments: CVarArg...) -> String {
        switch key {
        case "pdf.pagePosition":
            return String(format: "%@/%@", arguments: arguments)
        case "status.indexingFolder": return "正在索引文件夹…"
        case "canvas.noPreview": return "无法预览此图片"
        case "dialog.openImage.action": return "打开"
        case "preview.passwordRequired": return "此文件需要密码"
        case "preview.fileTooLarge": return "文件过大，无法预览"
        case "preview.unreadable": return "文件无法读取"
        case "preview.cannotDecode": return "无法解码此图片"
        case "unsupportedFormat": return "不支持的格式"
        default: return key
        }
    }
}

// MARK: - AppKit 画布（复用 LumaView 的解码与浏览状态）

/// GIF 动画帧：CGImage 不可变，可在后台解码后直接交给主线程绘制。
private struct AnimatedFrame {
    let image: CGImage
    let delay: TimeInterval
}

@MainActor
final class ImageCanvas: NSView {
    weak var browser: ImageBrowserStore?
    var displayedImage: NSImage?
    var sourceSize: CGSize = .zero
    var viewportSize: CGSize = .zero
    weak var scrollView: NSScrollView?
    var onImageSizeChanged: ((CGSize) -> Void)?
    /// 拖入图片/文件夹时交给 AppDelegate 加载
    var onDropFiles: (([URL]) -> Void)?
    /// 进入 1:1 / 全屏后，下一次布局把图片放到可视区域正中。
    var centerOnNextResize = false
    private var panStart: NSPoint?
    private var panOrigin: NSPoint?
    /// 标题栏隐藏后窗口不好拖：按住图片任意处拖动 = 移动整个窗口。
    /// 放大后需要查看图片其它区域时，按住 Option 拖动仍可平移图片内容。
    private var windowDragMouse: NSPoint?
    private var windowDragOrigin: NSPoint?
    /// Only the newest selection may decode; rapid DEL presses would otherwise
    /// queue several full-size renders on two lanes and fall behind.
    private var renderOperation: Operation?

    /// GIF 动画状态：静态图片时 animatedFrames 为空。
    private var animatedFrames: [AnimatedFrame] = []
    private var animationIndex = 0
    private var animationTimer: Timer?
    /// 换图时让后台解码结果自动作废，避免旧 GIF 的帧覆盖新图。
    private var animationToken: UUID?

    private var fitScale: CGFloat {
        guard sourceSize.width > 0, sourceSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else { return 1 }
        let orientation = ViewerGeometry.displayedSize(for: sourceSize, rotation: browser?.quarterTurn ?? .zero) ?? sourceSize
        let raw = min(viewportSize.width / orientation.width, viewportSize.height / orientation.height)
        // 图片最大只显示到 100%（1 图片像素 = 1 点）。窗口比图片大时居中留白，
        // 不再强行放大填满窗口：小图就应该是小图。
        return min(1, raw)
    }

    func updateLayout() {
        guard let browser, let url = browser.selectedURL else {
            helperDebugLog("updateLayout no selectedURL")
            stopAnimation()
            displayedImage = nil
            sourceSize = .zero
            frame = NSRect(origin: .zero, size: viewportSize)
            needsDisplay = true
            return
        }
        let generation = browser.selectionGeneration
        helperDebugLog("updateLayout url=\(url.lastPathComponent) gen=\(generation)")
        // 换图/重解码时先停掉上一张 GIF 的帧播放，避免旧帧画到新图上。
        stopAnimation()
        let request = ImageRenderRequest(url: url, maxPixelSize: 3200, selectionGeneration: generation,
                                         pageIndex: browser.pdfPageIndex)
        renderOperation?.cancel()
        let operation = BlockOperation()
        operation.qualityOfService = .userInitiated
        renderOperation = operation
        operation.addExecutionBlock { [weak operation, weak self] in
            guard let operation, !operation.isCancelled else { return }
            let image = ImageDecoder.renderedImage(
                for: request,
                isCancelled: { operation.isCancelled }
            )
            Task { @MainActor [weak self] in
                guard let self, let browser = self.browser,
                      browser.selectedURL == url, browser.selectionGeneration == generation,
                      self.renderOperation === operation else {
                    helperDebugLog("render stale dropped url=\(url.lastPathComponent) gen=\(generation)")
                    return
                }
                helperDebugLog("render committed url=\(url.lastPathComponent) gen=\(generation)")
                self.renderOperation = nil
                self.displayedImage = image
                self.sourceSize = image.map { ViewerGeometry.decodedSize(for: $0) ?? $0.size } ?? .zero
                self.resizeToContent()
                self.onImageSizeChanged?(self.sourceSize)
                self.prepareAnimation(for: url, maxPixelSize: request.maxPixelSize, generation: generation)
                self.needsDisplay = true
                // 窗口不在前台时 AppKit 会把重绘推迟到窗口可见/被点击之后，
                // 表现为「新图已经解码好但画面还是旧的」。这里同步绘制一次。
                self.displayIfNeeded()
            }
        }
        ImageDecodeQueue.renders.addOperation(operation)
    }

    // MARK: - GIF 动画

    /// 静态图直接停掉计时器；后台解码完成后会按 token/generation 校验，
    /// 因此连续换图时旧 GIF 的帧不会覆盖新图。
    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        animatedFrames.removeAll(keepingCapacity: false)
        animationIndex = 0
        animationToken = nil
    }

    /// 只对真正的多帧 GIF 启动播放。首帧仍由 ImageDecoder 正常解码，
    /// 动画帧在后台准备，避免阻塞窗口加载。
    private func prepareAnimation(for url: URL, maxPixelSize: Int, generation: Int) {
        let token = UUID()
        animationToken = token
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let frames = Self.decodeAnimatedFrames(for: url, maxPixelSize: maxPixelSize),
                  !frames.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.animationToken == token,
                      self.browser?.selectedURL == url,
                      self.browser?.selectionGeneration == generation else { return }
                self.animatedFrames = frames
                self.animationIndex = 0
                self.scheduleNextFrame()
                self.needsDisplay = true
                self.displayIfNeeded()
                helperDebugLog("gif animation started url=\(url.lastPathComponent) frames=\(frames.count) delay0=\(frames[0].delay)")
            }
        }
    }

    /// 每帧按自己的延迟排一次一次性定时器，支持 GIF 里帧间隔不一致的情况。
    private func scheduleNextFrame() {
        animationTimer?.invalidate()
        guard !animatedFrames.isEmpty else { return }
        let delay = animatedFrames[animationIndex].delay
        animationTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] timer in
            Task { @MainActor in
                guard let self, timer === self.animationTimer else { return }
                self.advanceAnimation()
            }
        }
    }

    private func advanceAnimation() {
        guard !animatedFrames.isEmpty else { return }
        animationIndex = (animationIndex + 1) % animatedFrames.count
        needsDisplay = true
        displayIfNeeded()
        scheduleNextFrame()
    }

    /// CGImageSource 返回的每一帧都是合成后的完整画面，直接按帧延迟播放即可。
    nonisolated private static func decodeAnimatedFrames(for url: URL, maxPixelSize: Int) -> [AnimatedFrame]? {
        guard url.pathExtension.lowercased() == "gif",
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source),
              type == UTType.gif.identifier as CFString else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        var frames: [AnimatedFrame] = []
        let frameLimit = min(count, 300)
        frames.reserveCapacity(frameLimit)
        var totalPixels = 0
        let pixelBudget = 60_000_000
        for index in 0..<frameLimit {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gifProperties = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let rawDelay = (gifProperties?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue
                ?? (gifProperties?[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue
                ?? 0.1
            let delay = min(max(rawDelay, 0.01), 1.0)
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
                    ?? CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let pixels = image.width * image.height
            if totalPixels + pixels > pixelBudget { break }
            totalPixels += pixels
            frames.append(AnimatedFrame(image: image, delay: delay))
        }
        return frames.isEmpty ? nil : frames
    }

    func resizeToContent() {
        guard let browser, sourceSize.width > 0 else {
            frame = NSRect(origin: .zero, size: viewportSize)
            return
        }
        let orientation = ViewerGeometry.displayedSize(for: sourceSize, rotation: browser.quarterTurn) ?? sourceSize
        let scale = fitScale * browser.zoom
        let size = CGSize(width: max(viewportSize.width, orientation.width * scale),
                          height: max(viewportSize.height, orientation.height * scale))
        frame = NSRect(origin: .zero, size: size)

        // A newly selected image must never inherit the previous image's scroll
        // offset. Centre (or clamp) the viewport after every content-size change.
        let bounds = scrollView?.contentView.bounds ?? NSRect(origin: .zero, size: viewportSize)
        let maxX = max(0, size.width - viewportSize.width)
        let maxY = max(0, size.height - viewportSize.height)
        var origin = bounds.origin
        if centerOnNextResize {
            origin.x = maxX / 2
            origin.y = maxY / 2
            centerOnNextResize = false
        } else {
            origin.x = min(max(origin.x, 0), maxX)
            origin.y = min(max(origin.y, 0), maxY)
        }
        if origin != bounds.origin { scrollView?.contentView.bounds.origin = origin }
    }

    // MARK: - 拖入图片打开

    private static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes(Self.dragTypes)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes(Self.dragTypes)
    }

    private func fileURLs(from dragging: NSDraggingInfo) -> [URL] {
        guard let items = dragging.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return []
        }
        return items.filter { $0.isFileURL }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        panStart = convert(event.locationInWindow, from: nil)
        panOrigin = scrollView?.contentView.bounds.origin
        // 用屏幕坐标记录窗口拖动起点：窗口移动后 locationInWindow 会跟着变，不能作为基准。
        windowDragMouse = NSEvent.mouseLocation
        windowDragOrigin = window?.frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        // Option + 拖动：放大后平移图片内容（原行为保留）
        if event.modifierFlags.contains(.option) {
            guard let start = panStart, let origin = panOrigin, let bounds = scrollView?.contentView.bounds else { return }
            let point = convert(event.locationInWindow, from: nil)
            var next = origin
            next.x -= point.x - start.x
            next.y -= point.y - start.y
            let maxX = max(0, frame.width - bounds.width)
            let maxY = max(0, frame.height - bounds.height)
            next.x = min(max(next.x, 0), maxX)
            next.y = min(max(next.y, 0), maxY)
            scrollView?.contentView.bounds.origin = next
            return
        }
        // 默认：按住图片任意处拖动，移动看图窗口本身
        guard let mouse = windowDragMouse, let origin = windowDragOrigin, let win = window else { return }
        let current = NSEvent.mouseLocation
        var next = origin
        next.x += current.x - mouse.x
        next.y += current.y - mouse.y
        win.setFrameOrigin(next)
    }

    override func mouseUp(with event: NSEvent) {
        panStart = nil
        panOrigin = nil
        windowDragMouse = nil
        windowDragOrigin = nil
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.openHand.set()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    var scalingQuality: NSImageInterpolation = .high

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        guard sourceSize.width > 0 else { return }
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.current?.imageInterpolation = scalingQuality

        context.saveGState()
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        context.translateBy(x: center.x, y: center.y)
        let angle = CGFloat(browser?.quarterTurn.degrees ?? 0) * .pi / 180
        context.rotate(by: angle)
        let scale = fitScale * (browser?.zoom ?? 1)
        context.scaleBy(x: scale, y: scale)
        let target = NSRect(x: -sourceSize.width / 2, y: -sourceSize.height / 2,
                            width: sourceSize.width, height: sourceSize.height)
        if animationIndex < animatedFrames.count {
            // GIF 播放中：draw 用当前帧，颜色和方向与首帧完全一致。
            context.draw(animatedFrames[animationIndex].image, in: target)
        } else if let image = displayedImage {
            image.draw(in: target)
        }
        context.restoreGState()
    }
}

// MARK: - 底部工具栏（居中胶囊）

private func symbolButton(_ symbol: String, tooltip: String, target: AnyObject?, action: Selector) -> NSButton {
    let button = NSButton(frame: NSRect(x: 0, y: 0, width: 30, height: 28))
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
    button.image?.size = NSSize(width: 17, height: 17)
    button.imagePosition = .imageOnly
    button.bezelStyle = .rounded
    button.isBordered = false
    button.contentTintColor = .labelColor
    button.target = target
    button.action = action
    button.toolTip = tooltip
    return button
}

@MainActor
final class ViewerToolbar: NSView {
    weak var browser: ImageBrowserStore?
    weak var canvas: ImageCanvas?
    var onCrop: (() -> Void)?
    var onToggleOneToOne: (() -> Void)?
    /// 参数为 true 表示向右（顺时针）翻转 90°，结果由控制器写回原文件。
    var onRotate: ((Bool) -> Void)?

    private let zoomOut = symbolButton("minus.magnifyingglass", tooltip: "缩小", target: nil, action: #selector(zoomOutAction))
    private let zoomIn = symbolButton("plus.magnifyingglass", tooltip: "放大", target: nil, action: #selector(zoomInAction))
    private let fit = symbolButton("aspectratio", tooltip: "1:1 显示 / 适配窗口", target: nil, action: #selector(fitAction))
    private let previous = symbolButton("chevron.left", tooltip: "上一张", target: nil, action: #selector(previousAction))
    private let next = symbolButton("chevron.right", tooltip: "下一张", target: nil, action: #selector(nextAction))
    // 图标保持不变，但两个按钮的功能按用户要求对调：
    // 左边（rotate.left 图标）向右翻转，右边（rotate.right 图标）向左翻转。
    private let rotateLeft = symbolButton("rotate.left", tooltip: "向右翻转 90° 并覆盖保存到原文件", target: nil, action: #selector(rotateLeftAction))
    private let rotateRight = symbolButton("rotate.right", tooltip: "向左翻转 90° 并覆盖保存到原文件", target: nil, action: #selector(rotateRightAction))
    private let crop = symbolButton("crop", tooltip: "裁剪图片", target: nil, action: #selector(cropAction))
    private let separator1 = NSView()
    private let separator2 = NSView()
    private let separator3 = NSView()
    private let percentLabel = NSTextField(labelWithString: "—")
    private let positionLabel = NSTextField(labelWithString: "0/0")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.10, alpha: 0.88).cgColor
        layer?.cornerRadius = 16
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.45
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -3)

        fit.image = nil
        fit.title = "1:1"
        fit.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        fit.contentTintColor = .labelColor
        fit.toolTip = "1:1 显示"

        for button in [zoomOut, zoomIn, fit, previous, next, rotateLeft, rotateRight, crop] {
            button.target = self
            addSubview(button)
        }
        for separator in [separator1, separator2, separator3] {
            separator.wantsLayer = true
            separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
            addSubview(separator)
        }
        for label in [percentLabel, positionLabel] {
            label.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            label.textColor = .labelColor
            label.alignment = .center
            label.isSelectable = false
            addSubview(label)
        }
        layoutToolbar()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        layoutToolbar()
        centerInContainer()
    }

    fileprivate func centerInContainer() {
        guard let parent = superview else { return }
        let x = (parent.bounds.width - bounds.width) / 2
        if abs(frame.origin.x - x) > 0.5 { frame.origin.x = x }
    }

    private func layoutToolbar() {
        let h = bounds.height
        var x: CGFloat = 11
        func place(_ view: NSView, _ w: CGFloat, _ hgt: CGFloat = 28) {
            view.frame = NSRect(x: x, y: (h - hgt) / 2, width: w, height: hgt)
            x += w
        }
        func gap(_ w: CGFloat = 6) { x += w }

        place(zoomOut, 30); gap(2)
        place(percentLabel, 48, 20); gap(2)
        place(zoomIn, 30); gap(2)
        place(fit, 36); gap(6)
        place(separator1, 1, 16); gap(6)
        place(previous, 30); gap(2)
        place(positionLabel, 48, 20); gap(2)
        place(next, 30); gap(6)
        place(separator2, 1, 16); gap(6)
        place(rotateLeft, 30); gap(2)
        place(rotateRight, 30); gap(6)
        place(separator3, 1, 16); gap(6)
        place(crop, 30)

        let width = x + 11
        if abs(bounds.width - width) > 0.5 { frame.size.width = width }
    }

    func refresh() {
        guard let browser, let canvas else { return }
        let percent = canvas.sourceSize.width > 0
            ? Int((canvas.fitScaleForDisplay * browser.zoom * 100).rounded())
            : nil
        percentLabel.stringValue = percent.map { "\($0)%" } ?? "—"
        positionLabel.stringValue = browser.positionText.replacingOccurrences(of: " ", with: "")
        zoomOut.isEnabled = browser.zoom > 0.16
        zoomIn.isEnabled = browser.zoom < 11.9
        previous.isEnabled = browser.hasPrevious
        next.isEnabled = browser.hasNext
        crop.isEnabled = browser.selectedURL != nil && !browser.isScanning
    }

    @objc private func zoomOutAction() { canvas?.centerOnNextResize = true; browser?.zoomOut(); refresh() }
    @objc private func zoomInAction() { canvas?.centerOnNextResize = true; browser?.zoomIn(); refresh() }
    @objc private func fitAction() {
        if let onToggleOneToOne {
            onToggleOneToOne()
            refresh()
            return
        }
        guard let canvas, canvas.fitScaleForDisplay > 0 else { browser?.fitImage(); return }
        browser?.zoom = min(12, max(0.15, 1 / canvas.fitScaleForDisplay))
        refresh()
    }
    @objc private func previousAction() { browser?.previous(); refresh() }
    @objc private func nextAction() { browser?.next(); refresh() }
    @objc private func rotateLeftAction() { onRotate?(true); refresh() }
    @objc private func rotateRightAction() { onRotate?(false); refresh() }
    @objc private func cropAction() { onCrop?() }
}

extension ImageCanvas {
    var fitScaleForDisplay: CGFloat { fitScale }
}

// MARK: - 自绘标题条与无边框窗口
//
// 用无边框窗口的原因：带标题栏的窗口，内容视图会被透明标题栏压住 32pt，
// 标题栏属于窗口而不是内容视图，左上/右上两个角永远被红黄绿按钮和拖动区吃掉，
// 斜角缩放没法做。改成无边框后四个角都在内容视图里，角手柄才能真正响应。

@MainActor
final class ViewerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 顶部自绘标题条：左侧红黄绿三个圆点，其余区域按住可拖动窗口。
@MainActor
final class ViewerTitleBar: NSView {
    static let height: CGFloat = 34

    /// 红点点击：交给控制器走完整退出流程（注销 PID 登记 + 结束进程）
    var onClose: (() -> Void)?

    /// 标题条中间显示当前文件名（红框区域）。
    var fileName: String = "" {
        didSet {
            guard fileName != oldValue else { return }
            nameLabel.stringValue = fileName
            nameLabel.toolTip = fileName.isEmpty ? nil : fileName
        }
    }

    private var closeButton: NSButton!
    private var minimizeButton: NSButton!
    private var zoomButton: NSButton!
    private let nameLabel = NSTextField(labelWithString: "")

    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        closeButton = makeDot(color: NSColor(srgbRed: 1.00, green: 0.37, blue: 0.34, alpha: 1), action: #selector(closeTapped))
        minimizeButton = makeDot(color: NSColor(srgbRed: 1.00, green: 0.74, blue: 0.18, alpha: 1), action: #selector(minimizeTapped))
        zoomButton = makeDot(color: NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1), action: #selector(zoomTapped))
        addSubview(closeButton)
        addSubview(minimizeButton)
        addSubview(zoomButton)
        nameLabel.font = .systemFont(ofSize: 12)
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.isSelectable = false
        addSubview(nameLabel)
    }

    /// 圆点和文件名之外都交给标题条自己，这样在文件名上按住也能拖动窗口。
    /// hitTest 收到的是父视图坐标系的点，必须用 frame.contains 判断：
    /// 无条件返回 self 会把整个窗口（包括底部工具栏）的点击全部吃掉。
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let hit = super.hitTest(point)
        if hit === closeButton || hit === minimizeButton || hit === zoomButton { return hit }
        return self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func makeDot(color: NSColor, action: Selector) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 11, width: 12, height: 12))
        button.isBordered = false
        button.title = ""
        button.target = self
        button.action = action
        button.wantsLayer = true
        button.layer?.backgroundColor = color.cgColor
        button.layer?.cornerRadius = 6
        return button
    }

    override func layout() {
        super.layout()
        let y = (bounds.height - 12) / 2
        closeButton.frame = NSRect(x: 16, y: y, width: 12, height: 12)
        minimizeButton.frame = NSRect(x: 36, y: y, width: 12, height: 12)
        zoomButton.frame = NSRect(x: 56, y: y, width: 12, height: 12)
        // 左右各让 76pt / 16pt，文件名居中且不会压到三个圆点。
        nameLabel.frame = NSRect(x: 76, y: (bounds.height - 16) / 2,
                                 width: max(0, bounds.width - 76 - 16), height: 16)
    }

    @objc private func closeTapped() {
        if let onClose {
            onClose()
        } else {
            window?.close()
        }
    }
    @objc private func minimizeTapped() { window?.miniaturize(nil) }
    @objc private func zoomTapped() { window?.zoom(nil) }

    /// 拖动起点：标题条按住期间用鼠标绝对位移移窗（与画布拖动一致，比 delta 稳）。
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var isTitleBarDragging = false

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.zoom(nil)
            return
        }
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        isTitleBarDragging = true
        helperDebugLog("titleBar mouseDown start=\(dragStartMouse)")
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, isTitleBarDragging else { return }
        let now = NSEvent.mouseLocation
        helperDebugLog("titleBar drag now=\(now)")
        window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + (now.x - dragStartMouse.x),
                                      y: dragStartOrigin.y + (now.y - dragStartMouse.y)))
    }

    override func mouseUp(with event: NSEvent) {
        isTitleBarDragging = false
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .arrow)
    }
}

// MARK: - 翻到头时的短暂提示（图片下方、工具栏上方）

/// 只做提示：出现约 0.5 秒后淡出，不吃鼠标事件。
@MainActor
final class ViewerToast: NSView {
    static let height: CGFloat = 30
    /// 图片区底部到窗口底边的留白（工具栏 62pt）+ 间距。
    static let bottomOffset: CGFloat = 62 + 10

    private let label = NSTextField(labelWithString: "")
    private var hideTimer: Timer?
    private var generation = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.10, alpha: 0.88).cgColor
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        alphaValue = 0
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: String, in host: NSView, duration: TimeInterval = 0.5) {
        generation += 1
        let token = generation
        hideTimer?.invalidate()

        label.stringValue = text
        label.sizeToFit()
        let width = min(max(80, host.bounds.width - 40), label.frame.width + 28)
        frame = NSRect(x: round((host.bounds.width - width) / 2),
                       y: Self.bottomOffset, width: width, height: Self.height)
        label.frame = NSRect(x: 0, y: (Self.height - label.frame.height) / 2,
                             width: width, height: label.frame.height)

        alphaValue = 0
        isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.08
            animator().alphaValue = 1
        }
        hideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.beginHide(token: token) }
        }
    }

    private func beginHide(token: Int) {
        guard generation == token else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token else { return }
                self.isHidden = true
            }
        }
    }
}

// MARK: - 窗口边缘缩放（画布铺满窗口时四周仍可拖拽调整大小）
@MainActor
final class WindowResizeHandle: NSView {
    enum Edge: CaseIterable {
        case left, right, top, bottom
        case topLeft, topRight, bottomLeft, bottomRight

        /// 角手柄同时改变宽和高；边手柄只改变一个方向。
        var isCorner: Bool {
            switch self {
            case .topLeft, .topRight, .bottomLeft, .bottomRight: return true
            default: return false
            }
        }

        var movesLeft: Bool {
            switch self {
            case .left, .topLeft, .bottomLeft: return true
            default: return false
            }
        }

        var movesRight: Bool {
            switch self {
            case .right, .topRight, .bottomRight: return true
            default: return false
            }
        }

        var movesTop: Bool {
            switch self {
            case .top, .topLeft, .topRight: return true
            default: return false
            }
        }

        var movesBottom: Bool {
            switch self {
            case .bottom, .bottomLeft, .bottomRight: return true
            default: return false
            }
        }
    }

    let edge: Edge
    private weak var targetWindow: NSWindow?
    private var startFrame: NSRect = .zero
    private let minimumFrameSize = NSSize(width: 480, height: 360)

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var cursor: NSCursor {
        switch edge {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        // 系统没有公开的对角缩放光标，用横向光标提示这里可以拖动缩放。
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return .resizeLeftRight
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: cursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor.set()
    }

    private var startMouse: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        targetWindow = window
        startFrame = window.frame
        startMouse = NSEvent.mouseLocation
    }

    /// 以按下时的窗口 frame 与鼠标位置为基准做绝对位移：
    /// 用增量 delta 时，合成事件（自动化测试）里 delta 恒为 0 完全不动；
    /// 用绝对基准又不会像「逐帧累积 frame」那样被上一次 setFrame 干扰。
    override func mouseDragged(with event: NSEvent) {
        guard let window = targetWindow else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - startMouse.x
        let dy = now.y - startMouse.y        // 屏幕坐标，向上为正
        guard dx != 0 || dy != 0 else { return }

        let minSize = window.minSize.width > 0 && window.minSize.height > 0
            ? window.minSize : minimumFrameSize
        var frame = startFrame

        if edge.movesLeft {
            let width = max(minSize.width, startFrame.width - dx)
            frame.origin.x = startFrame.maxX - width
            frame.size.width = width
        } else if edge.movesRight {
            frame.size.width = max(minSize.width, startFrame.width + dx)
        }

        if edge.movesBottom {
            let height = max(minSize.height, startFrame.height - dy)
            frame.origin.y = startFrame.maxY - height
            frame.size.height = height
        } else if edge.movesTop {
            frame.size.height = max(minSize.height, startFrame.height + dy)
        }

        window.setFrame(frame, display: true)
    }
    override func mouseUp(with event: NSEvent) {
        targetWindow = nil
    }
}

// MARK: - 裁剪浮层

@MainActor
final class CropOverlay: NSView {
    private let image: NSImage
    private let cgImage: CGImage
    private let onCancel: () -> Void
    private let onConfirm: (CGImage, CGRect) -> Void
    private var imageRect: NSRect = .zero
    private var selection: NSRect = .zero

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight
    }
    private enum DragMode {
        case none
        case create
        case move
        case resize(Handle)
    }
    private var dragMode: DragMode = .none
    private var dragStart: NSPoint = .zero
    private var originalSelection: NSRect = .zero
    private let handleSize: CGFloat = 8
    private let handleHitRadius: CGFloat = 11
    private let minimumSelection: CGFloat = 16
    private var previousMouseMoved = false

    init(image: NSImage, cgImage: CGImage, frame: NSRect,
         onCancel: @escaping () -> Void,
         onConfirm: @escaping (CGImage, CGRect) -> Void) {
        self.image = image
        self.cgImage = cgImage
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.84).cgColor
        previousMouseMoved = window?.acceptsMouseMovedEvents ?? false
        window?.acceptsMouseMovedEvents = true

        let side: CGFloat = 40
        let maxRect = NSRect(x: side, y: side + 52, width: bounds.width - side * 2, height: bounds.height - side * 2 - 80)
        let scale = min(maxRect.width / CGFloat(cgImage.width), maxRect.height / CGFloat(cgImage.height))
        let size = NSSize(width: CGFloat(cgImage.width) * scale, height: CGFloat(cgImage.height) * scale)
        imageRect = NSRect(x: maxRect.midX - size.width / 2, y: maxRect.midY - size.height / 2,
                           width: size.width, height: size.height)

        let confirm = NSButton(frame: NSRect(x: bounds.maxX - 200, y: 14, width: 118, height: 28))
        confirm.title = "裁剪并保存"
        let cancel = NSButton(frame: NSRect(x: bounds.maxX - 76, y: 14, width: 60, height: 28))
        cancel.title = "取消"
        confirm.bezelStyle = .rounded
        cancel.bezelStyle = .rounded
        confirm.target = self
        cancel.target = self
        confirm.action = #selector(confirmCrop)
        cancel.action = #selector(cancelCrop)
        addSubview(confirm)
        addSubview(cancel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func removeFromSuperview() {
        window?.acceptsMouseMovedEvents = previousMouseMoved
        super.removeFromSuperview()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        image.draw(in: imageRect)
        guard selection.width > 2, selection.height > 2 else { return }
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSRect(x: imageRect.minX, y: imageRect.minY, width: imageRect.width, height: max(0, selection.minY - imageRect.minY)).fill()
        NSRect(x: imageRect.minX, y: selection.maxY, width: imageRect.width, height: max(0, imageRect.maxY - selection.maxY)).fill()
        NSRect(x: imageRect.minX, y: selection.minY, width: max(0, selection.minX - imageRect.minX), height: selection.height).fill()
        NSRect(x: selection.maxX, y: selection.minY, width: max(0, imageRect.maxX - selection.maxX), height: selection.height).fill()
        NSColor.white.setStroke()
        let path = NSBezierPath(rect: selection)
        path.lineWidth = 1.5
        path.stroke()

        // 八方向手柄：拖动角点/边中点可调整裁剪框大小
        for point in handlePoints(selection).values {
            let handle = NSRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2,
                                width: handleSize, height: handleSize)
            NSColor.white.setFill()
            NSBezierPath(rect: handle).fill()
            NSColor.black.withAlphaComponent(0.75).setStroke()
            let border = NSBezierPath(rect: handle)
            border.lineWidth = 1
            border.stroke()
        }
    }

    private func clamp(_ point: NSPoint) -> NSPoint {
        NSPoint(x: min(max(point.x, imageRect.minX), imageRect.maxX),
                y: min(max(point.y, imageRect.minY), imageRect.maxY))
    }

    private func handlePoints(_ rect: NSRect) -> [Handle: NSPoint] {
        [
            .topLeft: NSPoint(x: rect.minX, y: rect.maxY),
            .top: NSPoint(x: rect.midX, y: rect.maxY),
            .topRight: NSPoint(x: rect.maxX, y: rect.maxY),
            .left: NSPoint(x: rect.minX, y: rect.midY),
            .right: NSPoint(x: rect.maxX, y: rect.midY),
            .bottomLeft: NSPoint(x: rect.minX, y: rect.minY),
            .bottom: NSPoint(x: rect.midX, y: rect.minY),
            .bottomRight: NSPoint(x: rect.maxX, y: rect.minY)
        ]
    }

    private func hitHandle(_ point: NSPoint) -> Handle? {
        guard selection.width > 4, selection.height > 4 else { return nil }
        return handlePoints(selection).first { _, handlePoint in
            abs(point.x - handlePoint.x) <= handleHitRadius &&
            abs(point.y - handlePoint.y) <= handleHitRadius
        }?.key
    }

    override func mouseDown(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        dragStart = point
        originalSelection = selection
        if let handle = hitHandle(point) {
            dragMode = .resize(handle)
        } else if selection.width > 4, selection.height > 4, selection.contains(point) {
            dragMode = .move
        } else {
            dragMode = .create
            selection = NSRect(origin: point, size: .zero)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        switch dragMode {
        case .create:
            selection = NSRect(x: min(dragStart.x, point.x), y: min(dragStart.y, point.y),
                               width: abs(point.x - dragStart.x), height: abs(point.y - dragStart.y))
        case .move:
            var origin = NSPoint(x: originalSelection.origin.x + point.x - dragStart.x,
                                 y: originalSelection.origin.y + point.y - dragStart.y)
            origin.x = min(max(origin.x, imageRect.minX), imageRect.maxX - originalSelection.width)
            origin.y = min(max(origin.y, imageRect.minY), imageRect.maxY - originalSelection.height)
            selection = NSRect(origin: origin, size: originalSelection.size)
        case .resize(let handle):
            var left = originalSelection.minX
            var right = originalSelection.maxX
            var bottom = originalSelection.minY
            var top = originalSelection.maxY
            switch handle {
            case .left, .topLeft, .bottomLeft: left = min(point.x, right - minimumSelection)
            case .right, .topRight, .bottomRight: right = max(point.x, left + minimumSelection)
            default: break
            }
            switch handle {
            case .bottom, .bottomLeft, .bottomRight: bottom = min(point.y, top - minimumSelection)
            case .top, .topLeft, .topRight: top = max(point.y, bottom + minimumSelection)
            default: break
            }
            selection = NSRect(x: left, y: bottom, width: right - left, height: top - bottom)
        case .none:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragMode = .none
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        let cursor: NSCursor
        if let handle = hitHandle(point) {
            switch handle {
            case .left, .right: cursor = .resizeLeftRight
            case .top, .bottom: cursor = .resizeUpDown
            default: cursor = .crosshair
            }
        } else if selection.width > 4, selection.height > 4, selection.contains(point) {
            cursor = .openHand
        } else {
            cursor = .crosshair
        }
        cursor.set()
    }

    @objc private func confirmCrop() {
        guard selection.width > 4, selection.height > 4 else { return }
        let scaleX = CGFloat(cgImage.width) / imageRect.width
        let scaleY = CGFloat(cgImage.height) / imageRect.height
        let rect = CGRect(x: (selection.minX - imageRect.minX) * scaleX,
                          y: (imageRect.maxY - selection.maxY) * scaleY,
                          width: selection.width * scaleX,
                          height: selection.height * scaleY).integral
        onConfirm(cgImage, rect)
    }

    @objc private func cancelCrop() { onCancel() }
}

// MARK: - AppDelegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var scrollView: NSScrollView!
    private var canvas: ImageCanvas!
    private var toolbar: ViewerToolbar!
    private var resizeHandles: [WindowResizeHandle] = []
    private var titleBar: ViewerTitleBar!
    private var toast: ViewerToast!
    private var browser = ImageBrowserStore()
    private var settings = ViewerSettings.load()
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?
    private var hitTestMonitor: Any?
    private var notificationObservers: [NSObjectProtocol] = []
    private var settingsTimer: Timer?
    private var cropOverlay: CropOverlay?
    private var lastWheelPage = Date.distantPast
    private var lastWheelEvent = Date.distantPast
    /// 鼠标/触控板常把一次滚动拆成多个小 delta，单看某个事件会漏翻页。
    private var wheelAccumulatedDelta: CGFloat = 0
    /// 进入 1:1 前的窗口位置，退出 1:1 时还原。
    private var savedFrameBeforeOneToOne: NSRect?
    private var oneToOneActive = false
    /// 修饰键+滚轮缩放：一次连续操作从 100% 开始，松开后下次重新从 100% 起。
    private var modifierZoomActive = false
    /// objectWillChange 对任何 @Published 属性变化都会触发（files/isScanning/status/zoom…），
    /// 若每次都 updateLayout 会反复 cancel 正在进行的解码：实测一次双击产生 176 次
    /// updateLayout、104 次 render stale dropped。只有「选中文件/页码」真正变化时才需要重解码。
    private var lastLayoutSignature: String?
    /// 已经按图片尺寸适配过窗口的 URL；复用窗口打开新图时据此重新适配。
    private var lastFittedURL: URL?
    /// 阻止 App Nap：后台的看图窗口被降频后，双击打开的新图要等用户点击才刷新。
    private var activityToken: NSObjectProtocol?
    /// 正在走关闭流程（避免 windowWillClose 与 closeViewer 互相重入）。
    private var isClosing = false
    /// 翻转写盘进行中，避免连按快捷键排队写同一个文件。
    private var isRotatingAndSaving = false

    /// 滚轮翻页节流：90% 固定为 0.2 秒，避免一次连续滚动翻太快。
    /// 0% = 0.80s，90% = 0.20s，100% = 0.12s。
    private var wheelPageInterval: TimeInterval {
        let value = min(max(settings.wheelSensitivity, 0), 1)
        if value <= 0.9 {
            return 0.80 - (0.80 - 0.20) * (value / 0.9)
        }
        return 0.20 - (0.20 - 0.12) * ((value - 0.9) / 0.1)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // 后台窗口也保持正常刷新节奏，避免 App Nap 把重绘推到用户点击之后。
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "XSpace 看图需要立即刷新窗口内容"
        )
        // 看图助手在 Dock 中显示 LumaView 原生图标
        NSApp.applicationIconImage = NSImage(named: "LumaView")
        // 先装好通知监听再登记：主程序以登记为「助手就绪」信号，
        // 登记之后发出的加载通知必须已经有监听者接收。
        installOpenRequestObservers()
        ViewerInstanceRegistry.register(Int(ProcessInfo.processInfo.processIdentifier))
        buildMenu()

        canvas = ImageCanvas()
        canvas.browser = browser
        canvas.wantsLayer = true

        // 左右各留 10pt、底部 62pt 给工具栏：图片区域不直接顶到窗口边缘，
        // 窗口四周才有干净的拖拽区可以调整大小（画布不会吞掉鼠标事件）。
        // 具体 frame 由 layoutContent() 按窗口尺寸和透明标题栏高度计算。
        scrollView = NSScrollView(frame: NSRect(x: 10, y: 62, width: 940, height: 590))
        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        canvas.scrollView = scrollView
        scrollView.autoresizingMask = []
        scrollView.drawsBackground = false

        toolbar = ViewerToolbar(frame: NSRect(x: 0, y: 14, width: 430, height: 40))
        toolbar.autoresizingMask = [.maxYMargin]
        toolbar.browser = browser
        toolbar.canvas = canvas
        toolbar.onCrop = { [weak self] in self?.beginCrop() }
        toolbar.onToggleOneToOne = { [weak self] in self?.toggleOneToOne() }
        toolbar.onRotate = { [weak self] clockwise in
            self?.rotateAndSave(clockwise: clockwise)
        }
        canvas.onImageSizeChanged = { [weak self] size in
            guard let self, let url = self.browser.selectedURL else { return }
            // 复用窗口打开新图时同样按新图尺寸重设窗口；同一张图的重复渲染不重复调整。
            guard self.lastFittedURL != url else { return }
            let isFirstImage = self.lastFittedURL == nil
            self.lastFittedURL = url
            // 换图后旧的 1:1 状态不再适用，避免下次点 1:1 跳回上一张图的窗口位置。
            self.oneToOneActive = false
            self.savedFrameBeforeOneToOne = nil
            helperDebugLog("fitWindow url=\(url.lastPathComponent) size=\(size)")
            self.fitWindowToScreen(imageSize: size, centersWindow: isFirstImage)
        }
        // 拖入图片/文件夹：加载第一张，其余作为当前文件夹的浏览项由浏览器处理
        canvas.onDropFiles = { [weak self] urls in
            Task { @MainActor in self?.loadDropped(urls) }
        }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 680))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1).cgColor
        container.addSubview(scrollView)
        container.addSubview(toolbar)
        titleBar = ViewerTitleBar()
        titleBar.frame = NSRect(x: 0, y: 680 - ViewerTitleBar.height, width: 960, height: ViewerTitleBar.height)
        titleBar.autoresizingMask = [.width, .minYMargin]
        titleBar.onClose = { [weak self] in self?.closeViewer() }
        container.addSubview(titleBar)
        // 翻到头时的提示条：图片下方、工具栏上方，只在需要时短暂出现。
        toast = ViewerToast()
        container.addSubview(toast)
        browser.onBoundaryReached = { [weak self] isLast in
            self?.showBoundaryHint(isLast: isLast)
        }
        browser.onArrivedAtBoundary = { [weak self] isLast in
            self?.showArrivalHint(isLast: isLast)
        }
        // 角手柄最后加入，盖在标题条之上：斜角拖拽优先于「拖动窗口」。
        installResizeHandles(in: container)

        window = ViewerWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                              // .closable/.miniaturizable 必须有：performClose(_:) 与 miniaturize(_:)
                              // 对没有对应 styleMask 的窗口是空操作（自绘红黄绿点点了没反应就是这个原因）。
                              styleMask: [.borderless, .resizable, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "XSpace 看图"
        // 看图窗口默认浮在其它软件窗口之上，可在设置中关闭
        window.level = settings.windowFloating ? .floating : .normal
        window.appearance = NSAppearance(named: .darkAqua)
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.delegate = self
        window.contentView = container
        window.minSize = NSSize(width: 480, height: 360)
        container.layer?.cornerRadius = 10
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        layoutContent()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        browser.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.syncUI() }
        }.store(in: &cancellables)

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .otherMouseDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            return MainActor.assumeIsolated { self.handle(event) }
        }

        if ProcessInfo.processInfo.environment["XSPACE_DEBUG_HITTEST"] != nil {
            hitTestMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      let container = window.contentView else { return event }
                MainActor.assumeIsolated {
                    let point = container.convert(event.locationInWindow, from: nil)
                    let hit = container.hitTest(point)
                    let name = hit.map { String(describing: type(of: $0)) } ?? "nil"
                    var chain = "hit=\(name) at \(Int(point.x)),\(Int(point.y))"
                    if let hit {
                        chain += " frame=\(Int(hit.frame.origin.x)),\(Int(hit.frame.origin.y)) \(Int(hit.frame.width))x\(Int(hit.frame.height))"
                    }
                    for sub in container.subviews {
                        chain += "\n  sub \(type(of: sub)) frame=\(Int(sub.frame.origin.x)),\(Int(sub.frame.origin.y)) \(Int(sub.frame.width))x\(Int(sub.frame.height)) hidden=\(sub.isHidden) alpha=\(sub.alphaValue)"
                    }
                    helperDebugLog(chain)
                }
                return event
            }
        }

        settingsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let latest = ViewerSettings.load()
            Task { @MainActor in
                if latest.cacheClearToken != self.settings.cacheClearToken {
                    ImageMemoryCache.shared.clearAll()
                }
                if latest != self.settings {
                    self.settings = latest
                    self.applyAdvancedSettings()
                    self.syncUI()
                }
                self.writeCacheStats()
            }
        }
        RunLoop.main.add(settingsTimer!, forMode: .common)

        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") }
        let urls = args.compactMap { URL(string: $0) }.filter { $0.isFileURL && ImageFile.canOpen($0) }
        if let first = urls.first {
            browser.open(file: first)
            for extra in urls.dropFirst() { openSeparateWindow(for: extra) }
        }
        applyAdvancedSettings()
        syncUI()

    }

    /// 加载拖入窗口的图片/文件夹（拖放与「打开」通知共用同一入口）
    @MainActor private func loadDropped(_ urls: [URL]) {
        guard let first = urls.first(where: { ImageFile.canOpen($0) }) else {
            helperDebugLog("loadDropped no canOpen url in \(urls.map(\.lastPathComponent))")
            return
        }
        helperDebugLog("loadDropped open \(first.lastPathComponent), current=\(browser.selectedURL?.lastPathComponent ?? "nil")")
        // 先把窗口带到最前再切换图片：助手在后台时窗口的重绘会被推迟，
        // 用户会看到「双击后还是旧图，点一下窗口才显示新图」。
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        browser.open(url: first)
        helperDebugLog("after open browser.selectedURL=\(browser.selectedURL?.lastPathComponent ?? "nil")")
        // 不等待 Combine 的异步回调，立刻同步一次布局/渲染请求。
        syncUI()
        window.displayIfNeeded()
    }

    /// 主程序在单窗口模式（或多窗口达到 5 个上限）时，通过分布式通知
    /// 让指定实例直接加载新图片，而不是再启动一个进程。
    private func installOpenRequestObservers() {
        let center = DistributedNotificationCenter.default()
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        notificationObservers.append(center.addObserver(
            forName: ViewerInstanceRegistry.openNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let info = note.userInfo as? [String: Any],
                  info["targetPID"] as? Int == pid,
                  let strings = info["urls"] as? [String] else { return }
            let urls = strings.compactMap { URL(string: $0) }
                .filter { $0.isFileURL }
            helperDebugLog("recv open notification targetPID=\(pid) urls=\(urls.map(\.lastPathComponent))")
            Task { @MainActor in self.loadDropped(urls) }
        })
        notificationObservers.append(center.addObserver(
            forName: ViewerInstanceRegistry.closeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let info = note.userInfo as? [String: Any],
                  info["targetPID"] as? Int == pid else { return }
            Task { @MainActor in self.closeViewer() }
        })
    }

    /// Esc / 红点关闭看图窗口；同时退出进程，避免留下无窗口的 Dock 图标。
    private func closeViewer() {
        guard !isClosing else { return }
        isClosing = true
        ViewerInstanceRegistry.unregister(Int(ProcessInfo.processInfo.processIdentifier))
        window.close()
        NSApp.terminate(nil)
    }

    /// 走了别的关闭路径（Cmd+W 等）时也要注销登记并退出，别留下无窗口进程。
    func windowWillClose(_ notification: Notification) {
        guard !isClosing else { return }
        isClosing = true
        ViewerInstanceRegistry.unregister(Int(ProcessInfo.processInfo.processIdentifier))
        NSApp.terminate(nil)
    }

    /// 把高级设置同步到渲染管线。
    private func applyAdvancedSettings() {
        ImageMemoryCache.shared.thumbnailCacheEnabled = settings.thumbnailCacheEnabled
        ImageDecoder.hdrMode = settings.hdrMode
        let qualities: [NSImageInterpolation] = [.none, .medium, .high]
        canvas.scalingQuality = qualities[min(max(settings.scalingQuality, 0), 2)]
        canvas.needsDisplay = true
        // 置顶开关改动后 1 秒内生效，无需重开窗口
        let wanted: NSWindow.Level = settings.windowFloating ? .floating : .normal
        if window.level != wanted { window.level = wanted }
    }

    /// 缓存统计写到共享文件，偏好设置页读取后显示（纯内存缓存，不落盘图片）。
    private func writeCacheStats() {
        let stats = ImageMemoryCache.shared.thumbnailStats
        let dict: [String: Any] = ["bytes": stats.bytes, "count": stats.count]
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = base.appendingPathComponent("XSpace/imageViewerCacheStats.json")
        try? data.write(to: url, options: .atomic)
    }

    func applicationWillTerminate(_ notification: Notification) {
        ViewerInstanceRegistry.unregister(Int(ProcessInfo.processInfo.processIdentifier))
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
        activityToken = nil
        notificationObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        notificationObservers.removeAll()
        if settings.clearCacheOnQuit { ImageMemoryCache.shared.clearAll() }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 XSpace 看图", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 XSpace 看图", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        appItem.submenu = appMenu
        main.addItem(appItem)
        NSApp.mainMenu = main
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        if cropOverlay != nil {
            if event.type == .keyDown && event.keyCode == 53 { dismissCrop(); return nil }
            return event
        }
        switch event.type {
        case .keyDown:
            if settings.deleteShortcut.matches(event) {
                do { _ = try browser.moveSelectedFileToTrash() }
                catch {
                    let alert = NSAlert()
                    alert.messageText = "无法移到废纸篓"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
                return nil
            }
            if settings.previousShortcut.matches(event) { browser.previous(); return nil }
            if settings.nextShortcut.matches(event) { browser.next(); return nil }
            if settings.rotateLeftShortcut.matches(event) { rotateAndSave(clockwise: false); return nil }
            if settings.rotateRightShortcut.matches(event) { rotateAndSave(clockwise: true); return nil }
            // 固定比例缩放：1 / 2 / 3 / 4 → 25% / 75% / 100% / 200%
            if settings.zoom25Shortcut.matches(event) { setPixelZoom(0.25); return nil }
            if settings.zoom75Shortcut.matches(event) { setPixelZoom(0.75); return nil }
            if settings.zoom100Shortcut.matches(event) { setPixelZoom(1.0); return nil }
            if settings.zoom200Shortcut.matches(event) { setPixelZoom(2.0); return nil }
            // ↑ / ↓ 默认与 ← / → 等效翻页，不作为可录制的快捷键展示。
            if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                if event.keyCode == 126 { browser.previous(); return nil }
                if event.keyCode == 125 { browser.next(); return nil }
            }
            if event.keyCode == 53 { closeViewer(); return nil }
        case .scrollWheel:
            let delta = event.deltaY
            guard delta != 0 else { return event }
            let activeModifiers = event.modifierFlags.intersection([.command, .option, .shift, .control]).rawValue
            let isZoomModifier = settings.wheelZoomModifier != 0
                && activeModifiers & settings.wheelZoomModifier == settings.wheelZoomModifier

            // 按住设置好的修饰键时，滚轮用于缩放而不是翻页。
            // 一次连续操作从 100%（原始像素）开始，上滚最大 300%，下滚最小 5%。
            if isZoomModifier {
                wheelAccumulatedDelta = 0
                if !modifierZoomActive {
                    modifierZoomActive = true
                    let fit = canvas.fitScaleForDisplay
                    browser.zoom = fit > 0 ? 1 / fit : 1
                }
                let fit = canvas.fitScaleForDisplay
                let pixelZoom = browser.zoom * fit
                let factor = CGFloat(pow(1.05, Double(delta)))
                let nextPixelZoom = min(3.0, max(0.05, pixelZoom * factor))
                browser.zoom = fit > 0 ? nextPixelZoom / fit : nextPixelZoom
                canvas.centerOnNextResize = true
                return nil
            }
            modifierZoomActive = false

            guard settings.wheelPaging,
                  event.modifierFlags.intersection([.command, .control]).isEmpty else { return event }

            let now = Date()
            // 停顿后重新开始一次滚动，避免上一次的余量被算进新手势。
            if now.timeIntervalSince(lastWheelEvent) > 0.35 { wheelAccumulatedDelta = 0 }
            lastWheelEvent = now
            // 反向滚动时丢弃之前的累计量。
            if (wheelAccumulatedDelta > 0 && delta < 0) || (wheelAccumulatedDelta < 0 && delta > 0) {
                wheelAccumulatedDelta = 0
            }
            wheelAccumulatedDelta = max(-3, min(3, wheelAccumulatedDelta + delta))

            let threshold: CGFloat = 1.0
            let enoughDelta = abs(wheelAccumulatedDelta) >= threshold
            if enoughDelta, now.timeIntervalSince(lastWheelPage) >= wheelPageInterval {
                lastWheelPage = now
                let goNext = settings.wheelReversed ? wheelAccumulatedDelta > 0 : wheelAccumulatedDelta < 0
                if goNext { browser.next() } else { browser.previous() }
                // 翻页后丢弃剩余累计量：连续滚轮每次最多翻一张，靠节流控制节奏。
                wheelAccumulatedDelta = 0
            }

            let contentFitsVertically = canvas.frame.height <= scrollView.contentView.bounds.height + 1
            // 翻页模式下吞掉事件，避免节流间隙里 NSScrollView 轻微挪动图片。
            return contentFitsVertically || enoughDelta ? nil : event
        case .otherMouseDown:
            if event.buttonNumber == 2, settings.middleClickFullscreen {
                window.toggleFullScreen(nil)
                return nil
            }
        default: break
        }
        return event
    }

    private func syncUI() {
        window.title = browser.windowTitle
        titleBar?.fileName = browser.windowTitle
        canvas.viewportSize = scrollView.contentView.bounds.size
        canvas.resizeToContent()
        // 只有「当前文件 / 页码 / 重新打开同文件」变化时才重建渲染任务。
        // 缩放、旋转、扫描进度、状态文案等变化只需 resize + refresh，不必重新解码，
        // 否则大量 updateLayout 互相 cancel，复用窗口加载新图时会卡在旧图或空白。
        let signature = "\(browser.selectedURL?.absoluteString ?? "")#\(browser.pdfPageIndex)#\(browser.selectionGeneration)"
        if signature != lastLayoutSignature {
            lastLayoutSignature = signature
            canvas.updateLayout()
        } else {
            // 旋转等只改方向、不改文件/页码的场景仍要重绘（draw 读取 quarterTurn），
            // 这里只重绘已解码图像，不重新解码，成本极低。
            canvas.needsDisplay = true
        }
        toolbar.refresh()
    }

    /// 刚好翻到第一张/最后一张时提示一次。
    private func showArrivalHint(isLast: Bool) {
        guard let container = window?.contentView else { return }
        toast?.show(isLast ? "这是最后一张图" : "这是第一张图", in: container)
    }

    /// 已经到头了还继续翻：区别于「刚好翻到」的提示，文案换成「已经是…了」。
    private func showBoundaryHint(isLast: Bool) {
        guard let container = window?.contentView else { return }
        toast?.show(isLast ? "已经是最后一张图了" : "已经是第一张图了", in: container)
    }

    /// 翻转并把结果写回原文件：大图编码在后台做，完成后重新解码当前图（旋转已落在像素上，视图归零）。
    private func rotateAndSave(clockwise: Bool) {
        guard let url = browser.selectedURL else { return }
        guard !isRotatingAndSaving else { return }
        guard let container = window?.contentView else { return }

        if browser.hasMultiplePDFPages || url.pathExtension.lowercased() == "pdf" {
            toast?.show("PDF 不支持写回，已临时翻转", in: container)
            browser.rotate(by: clockwise ? 90 : -90)
            return
        }

        isRotatingAndSaving = true
        toast?.show("正在翻转并保存…", in: container)
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = ImageRotationWriter.rotateInPlace(url: url, clockwise: clockwise)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isRotatingAndSaving = false
                guard let container = self.window?.contentView else { return }
                self.toast?.show(outcome.message, in: container)
                if outcome.saved {
                    // 像素已经在磁盘上转过了，视图旋转必须归零，否则会看见两次旋转。
                    self.browser.reloadSelectedImage()
                }
            }
        }
    }

    /// 按「实际像素比例」缩放：0.25 = 25%、1.0 = 100%、2.0 = 200%。
    /// 窗口同步按图片目标显示尺寸调整；zoom 在新窗口尺寸确定后再反算，
    /// 这样工具条百分比、屏幕上的像素比例和窗口大小三者始终一致。
    private func setPixelZoom(_ percent: CGFloat) {
        guard canvas.sourceSize.width > 0 else { return }
        modifierZoomActive = false
        oneToOneActive = false
        savedFrameBeforeOneToOne = nil
        let displayed = ViewerGeometry.displayedSize(for: canvas.sourceSize,
                                                     rotation: browser.quarterTurn) ?? canvas.sourceSize
        fitWindowToScreen(imageSize: displayed, pixelScale: percent)
        helperDebugLog("setPixelZoom \(Int(percent * 100))% fit=\(canvas.fitScaleForDisplay) zoom=\(browser.zoom)")
    }

    func windowDidResize(_ notification: Notification) {
        layoutContent()
        canvas.viewportSize = scrollView.contentView.bounds.size
        canvas.resizeToContent()
        canvas.needsDisplay = true
        toolbar.centerInContainer()
        toolbar.refresh()
        helperDebugLog("windowDidResize viewport=\(canvas.viewportSize) fit=\(canvas.fitScaleForDisplay) zoom=\(browser.zoom)")
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        canvas.centerOnNextResize = true
        canvas.viewportSize = scrollView.contentView.bounds.size
        canvas.resizeToContent()
    }

    /// 1:1 与适配缩放之间切换；进入 1:1 时窗口按图片原始像素（100%）调整，受屏幕限制。
    @objc private func toggleOneToOne() {
        guard let canvas else { return }
        modifierZoomActive = false
        let target = oneToOneZoom(for: canvas)
        let alreadyAtActualSize = abs(browser.zoom - target) < 0.02

        if alreadyAtActualSize, oneToOneActive {
            browser.zoom = 1
            oneToOneActive = false
            if let saved = savedFrameBeforeOneToOne {
                window.setFrame(saved, display: true)
                savedFrameBeforeOneToOne = nil
            }
        } else {
            if savedFrameBeforeOneToOne == nil {
                savedFrameBeforeOneToOne = window.frame
            }
            // 窗口按图片 100% 尺寸调整：图片本身不放大，窗口也只在需要时变大。
            fitWindowToScreen(imageSize: canvas.sourceSize)
            window.contentView?.layoutSubtreeIfNeeded()
            canvas.viewportSize = scrollView.contentView.bounds.size
            canvas.resizeToContent()
            browser.zoom = oneToOneZoom(for: canvas)
            // 必须在写入 1:1 缩放之后再请求居中：提前置位会被上一次
            // resizeToContent() 消费，结果按旧缩放计算并停在图片底部。
            canvas.centerOnNextResize = true
            oneToOneActive = true
        }

        canvas.viewportSize = scrollView.contentView.bounds.size
        canvas.resizeToContent()
        toolbar.refresh()
    }

    private func oneToOneZoom(for canvas: ImageCanvas) -> CGFloat {
        let fit = canvas.fitScaleForDisplay
        return fit > 0 ? min(12, max(0.15, 1 / fit)) : 1
    }

    /// 在内容视图四周装缩放感应条：图片画布铺满窗口后，系统自带的边缘热区
    /// 被内容视图盖住，这里提供明确的拖拽区域。
    /// 顶部一排放到标题栏下方——内容视图延伸到了透明标题栏底下，
    /// 贴在最上面的手柄会被标题栏的拖动区吃掉，导致左上/右上一类「斜角」拖不动。
    private func installResizeHandles(in container: NSView) {
        guard resizeHandles.isEmpty else { return }
        for edge in WindowResizeHandle.Edge.allCases {
            let handle = WindowResizeHandle(edge: edge)
            container.addSubview(handle, positioned: .above, relativeTo: nil)
            resizeHandles.append(handle)
        }
        layoutResizeHandles()
    }

    /// 图片区与工具栏的显式布局：顶部让开透明标题栏，底部留出工具栏。
    private func layoutContent() {
        guard let container = window?.contentView else { return }
        let bounds = container.bounds
        let inset = ViewerTitleBar.height
        titleBar?.frame = NSRect(x: 0, y: max(0, bounds.height - inset), width: bounds.width, height: inset)
        scrollView.frame = NSRect(x: 10, y: 62,
                                  width: max(0, bounds.width - 20),
                                  height: max(0, bounds.height - 62 - inset))
        layoutResizeHandles()
    }

    /// 按当前窗口尺寸重新摆放感应条；每次窗口尺寸变化都要调用一次。
    private func layoutResizeHandles() {
        guard let container = window?.contentView, !resizeHandles.isEmpty else { return }
        let bounds = container.bounds
        let width = bounds.width
        let height = bounds.height
        let thickness: CGFloat = 10
        let top = height - min(ViewerTitleBar.height, height / 4)
        let corner: CGFloat = 20

        for handle in resizeHandles {
            switch handle.edge {
            case .left:
                handle.frame = NSRect(x: 0, y: 0, width: thickness, height: max(0, top))
            case .right:
                handle.frame = NSRect(x: width - thickness, y: 0, width: thickness, height: max(0, top))
            case .top:
                handle.frame = NSRect(x: 0, y: max(0, top - thickness), width: width, height: thickness)
            case .bottom:
                handle.frame = NSRect(x: 0, y: 0, width: width, height: thickness)
            case .topLeft:
                handle.frame = NSRect(x: 0, y: max(0, top - corner), width: corner, height: corner)
            case .topRight:
                handle.frame = NSRect(x: max(0, width - corner), y: max(0, top - corner), width: corner, height: corner)
            case .bottomLeft:
                handle.frame = NSRect(x: 0, y: 0, width: corner, height: corner)
            case .bottomRight:
                handle.frame = NSRect(x: max(0, width - corner), y: 0, width: corner, height: corner)
            }
        }
    }

    /// 按图片显示尺寸设置窗口。默认 100%；传入 pixelScale 时按该像素比例
    /// （如 0.25 / 1 / 2）调整窗口，并用新窗口尺寸反算 zoom，保证实际显示比例准确。
    /// 图片像素不再被放大超过请求比例，小图就是小窗口；只受屏幕可用区域限制。
    private func fitWindowToScreen(imageSize: CGSize,
                                   centersWindow: Bool = false,
                                   pixelScale: CGFloat? = nil) {
        guard let screen = window.screen, imageSize.width > 0, imageSize.height > 0 else { return }
        let visible = screen.visibleFrame
        let scale = pixelScale ?? 1
        // scrollView 左右各留 10pt、底部 62pt 工具栏区域（见 scrollView 初始化）。
        let horizontalPadding: CGFloat = 20
        let toolbarArea: CGFloat = 62 + ViewerTitleBar.height
        var contentWidth = imageSize.width * scale + horizontalPadding
        var contentHeight = imageSize.height * scale + toolbarArea
        let limitWidth = visible.width * 0.92
        let limitHeight = visible.height * 0.92
        if contentWidth > limitWidth || contentHeight > limitHeight {
            let clampScale = min(limitWidth / contentWidth, limitHeight / contentHeight)
            contentWidth *= clampScale
            contentHeight *= clampScale
        }
        // 窗口自身有最小尺寸（480×360），更小的图片按最小窗口显示；
        // 实际像素比例由下面的 zoom 反算保证，不受最小窗口影响。
        window.setContentSize(NSSize(width: max(contentWidth, 452), height: max(contentHeight, 332)))
        let frame = window.frame
        if centersWindow {
            window.setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2,
                                          y: visible.midY - frame.height / 2))
        } else {
            // 换图只调整大小，保留用户已经拖好的窗口位置（仅限制在屏幕内）。
            var origin = frame.origin
            origin.x = min(max(origin.x, visible.minX), visible.maxX - frame.width)
            origin.y = min(max(origin.y, visible.minY), visible.maxY - frame.height)
            window.setFrameOrigin(origin)
        }

        window.contentView?.layoutSubtreeIfNeeded()
        canvas.viewportSize = scrollView.contentView.bounds.size
        if pixelScale != nil {
            let fit = canvas.fitScaleForDisplay
            if fit <= 0 { return }
            // 窗口被屏幕/最小尺寸限制时，靠 zoom 补足剩余比例，
            // 让图片仍按请求的 25% / 75% / 100% / 200% 显示。
            browser.zoom = min(40, max(0.02, scale / fit))
            canvas.centerOnNextResize = true
        }
        canvas.resizeToContent()
        canvas.needsDisplay = true
        window.displayIfNeeded()
        toolbar.centerInContainer()
        toolbar.refresh()
        helperDebugLog("finalWindow frame=\(window.frame) viewport=\(scrollView.contentView.bounds.size) fit=\(canvas.fitScaleForDisplay) zoom=\(browser.zoom)")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func openSeparateWindow(for url: URL) {
        guard ViewerInstanceRegistry.livePIDs().count < ViewerInstanceRegistry.maxInstances else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open([url], withApplicationAt: Bundle.main.bundleURL,
                                configuration: config, completionHandler: nil)
    }

    // MARK: 裁剪

    private func beginCrop() {
        guard let url = browser.selectedURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 6000
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        let overlay = CropOverlay(image: image, cgImage: cg, frame: window.contentView!.bounds,
                                  onCancel: { [weak self] in self?.dismissCrop() },
                                  onConfirm: { [weak self] cgImage, rect in
                                      self?.saveCrop(cgImage, rect, sourceURL: url)
                                  })
        cropOverlay = overlay
        window.contentView?.addSubview(overlay)
    }

    private func dismissCrop() {
        cropOverlay?.removeFromSuperview()
        cropOverlay = nil
    }

    private func saveCrop(_ cgImage: CGImage, _ rect: CGRect, sourceURL: URL) {
        guard let cropped = cgImage.cropping(to: rect) else { dismissCrop(); return }
        let base = (sourceURL.path as NSString).deletingPathExtension
        var target = URL(fileURLWithPath: base + "-cropped.png")
        var index = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = URL(fileURLWithPath: base + "-cropped-\(index).png")
            index += 1
        }
        guard let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            dismissCrop(); return
        }
        CGImageDestinationAddImage(dest, cropped, nil)
        guard CGImageDestinationFinalize(dest) else { dismissCrop(); return }
        dismissCrop()
        browser.open(file: target)
    }
}

@main
struct XSpaceImageViewerApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

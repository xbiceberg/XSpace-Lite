import Foundation
import AppKit

// MARK: - 7-Zip 开源版核心封装
// 工具：7-Zip 26.06 (https://www.7-zip.org) 源码编译的 arm64 命令行版 7zz
//      26.06 修复 CVE-2026-125742（LZX 解码器堆越界写入），旧版 25.01 受影响
// 格式能力：可创建 7z / ZIP / TAR / GZ / BZ2 / XZ；可解压 RAR / RAR5 / ISO / CAB 等
// 注意：RAR 为专有格式，开源版 7-Zip 只能解压，无法创建 RAR 压缩包。

enum SevenZip {
    /// 压缩包浏览窗口拖出的条目带这个标记，XSpace 主窗口据此强制“复制”而非“移动”，
    /// 避免把浏览用的临时文件搬走后无法继续拖放。
    static let archiveDragMarker = NSPasteboard.PasteboardType("com.xspace.archivebrowser.drag")
    /// 拖拽项额外的来源信息：原始压缩包路径 + 条目在包内的相对路径
    static let archiveDragArchive = NSPasteboard.PasteboardType("com.xspace.archivebrowser.archive")
    static let archiveDragEntry = NSPasteboard.PasteboardType("com.xspace.archivebrowser.entry")
    /// 拖拽项是不是文件夹：文件拖到窗格时扁平解压（只落地文件本身），文件夹保留结构。
    static let archiveDragIsDirectory = NSPasteboard.PasteboardType("com.xspace.archivebrowser.isDirectory")
    /// 已接管的拖拽 changeCount。拖动源在 endedAt 里据此避免重复解压；
    /// 不在拖拽过程中改写剪贴板，以免影响 AppKit 的拖放流程。
    private static let handledLock = NSLock()
    private static var handledDragChangeCounts: Set<String> = []

    /// 不同剪贴板的 changeCount 会从相同数字开始，必须带上剪贴板名称才能区分。
    private static func handledKey(for pasteboard: NSPasteboard) -> String {
        "\(pasteboard.name.rawValue):\(pasteboard.changeCount)"
    }

    static func markArchiveDragHandled(_ pasteboard: NSPasteboard) {
        let key = handledKey(for: pasteboard)
        handledLock.lock()
        handledDragChangeCounts.insert(key)
        // 只保留最近若干次，避免长期运行后无限增长
        if handledDragChangeCounts.count > 32,
           let oldest = handledDragChangeCounts.min() {
            handledDragChangeCounts.remove(oldest)
        }
        handledLock.unlock()
    }

    static func isArchiveDragHandled(_ pasteboard: NSPasteboard) -> Bool {
        let key = handledKey(for: pasteboard)
        handledLock.lock()
        defer { handledLock.unlock() }
        return handledDragChangeCounts.contains(key)
    }

    static let supportedExtensions: Set<String> = [
        "7z", "zip", "zipx", "rar", "tar", "gz", "tgz", "bz2", "tbz2",
        "xz", "txz", "zst", "iso", "cab", "arj", "lzh", "lha", "z", "wim",
        "vhd", "vhdx", "vmdk", "mbr", "dmg", "cpio", "deb", "rpm", "xar", "chm"
    ]

    static var toolURL: URL? {
        let bundled = Bundle.main.url(forResource: "7zz", withExtension: nil)
            ?? Bundle.main.url(forResource: "7zz", withExtension: "")
        if let bundled {
            // 旧版本安装包里的 7zz 可能丢了执行位（复制/解压时权限被抹掉），
            // 先尝试就地恢复，恢复不了再退回系统 PATH 中安装的 7zz。
            if !FileManager.default.isExecutableFile(atPath: bundled.path) {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bundled.path)
            }
            if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        }
        return findInPATH()
    }

    private static func findInPATH() -> URL? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        for directory in paths {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent("7zz")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    static func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if supportedExtensions.contains(ext) { return true }
        let lower = url.lastPathComponent.lowercased()
        return ["tar.gz", "tar.bz2", "tar.xz"].contains { lower.hasSuffix($0) }
    }

    struct RunResult {
        let stdout: String
        let stderr: String
        let code: Int32
        var ok: Bool { code == 0 }
    }

    @discardableResult
    static func run(_ args: [String]) -> RunResult {
        guard let tool = toolURL, FileManager.default.isExecutableFile(atPath: tool.path) else {
            return RunResult(stdout: "", stderr: L("找不到 7zz 工具"), code: -1)
        }
        let process = Process()
        process.executableURL = tool
        process.arguments = args
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
        } catch {
            return RunResult(stdout: "", stderr: error.localizedDescription, code: -1)
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return RunResult(
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? "",
            code: process.terminationStatus
        )
    }

    // MARK: - 列出压缩包内容

    struct Entry {
        let path: String
        let isDirectory: Bool
        let size: Int64
        let modified: String

        var displayName: String { (path as NSString).lastPathComponent }
    }

    static func list(_ archive: URL, password: String = "") -> [Entry] {
        var args = ["l", "-slt", "-y"]
        if !password.isEmpty { args.append("-p\(password)") }
        args.append(archive.path)
        let output = run(args).stdout
        var entries: [Entry] = []
        var fields: [String: String] = [:]

        func flush() {
            guard let path = fields["Path"], path != "--", !path.isEmpty else {
                fields.removeAll(); return
            }
            entries.append(Entry(
                path: path,
                isDirectory: fields["Folder"] == "+",
                size: Int64(fields["Size"] ?? "") ?? 0,
                modified: fields["Modified"] ?? ""
            ))
            fields.removeAll()
        }

        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                if !fields.isEmpty { flush() }
                continue
            }
            if line.hasPrefix("Path = ") {
                if !fields.isEmpty { flush() }
                fields["Path"] = String(line.dropFirst("Path = ".count))
            } else if let sep = line.range(of: " = ") {
                fields[String(line[..<sep.lowerBound])] = String(line[sep.upperBound...])
            }
        }
        if !fields.isEmpty { flush() }
        return entries
    }

    // MARK: - 压缩

    struct CompressOptions {
        var format: String = "7z"          // 7z / zip / tar
        var level: Int = 5                 // 0..9
        var dictionaryMB: Int = 32
        var volumeMB: Int = 0              // 0 = 不分卷
        var password: String = ""
        var deleteSource: Bool = false

        var fileExtension: String {
            switch format {
            case "zip": return "zip"
            case "tar": return "tar"
            default: return "7z"
            }
        }
    }

    /// 压缩 / 解压任务句柄：可在后台线程运行，UI 线程调用 cancel() 终止 7zz。
    final class ArchiveTask {
        private let lock = NSLock()
        private var _cancelled = false
        private var process: Process?

        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return _cancelled
        }

        func attach(_ process: Process) {
            lock.lock()
            self.process = process
            let cancelled = _cancelled
            lock.unlock()
            if cancelled, process.isRunning { process.terminate() }
        }

        func cancel() {
            lock.lock()
            _cancelled = true
            let running = process
            lock.unlock()
            if let running, running.isRunning { running.terminate() }
        }
    }

    /// 兼容旧调用点
    typealias CompressTask = ArchiveTask

    /// 压缩（可带进度与取消）。
    /// 7zz 用 `-bsp1` 把百分比进度写到 stdout，这里边读边回调；
    /// 调用方应在后台线程执行，回调也发生在该线程。
    /// - Parameters:
    ///   - progress: 0...1 的进度
    ///   - task: 传入后可用 cancel() 终止
    static func compress(_ urls: [URL], to archive: URL, options: CompressOptions,
                         task: ArchiveTask? = nil,
                         progress: ((Double) -> Void)? = nil) -> RunResult {
        guard !urls.isEmpty else { return RunResult(stdout: "", stderr: L("没有要压缩的文件"), code: -1) }
        guard let tool = toolURL, FileManager.default.isExecutableFile(atPath: tool.path) else {
            return RunResult(stdout: "", stderr: L("找不到 7zz 工具"), code: -1)
        }
        var args: [String] = ["a", "-t\(options.format)", "-y", "-mx=\(options.level)"]
        // ZIP 格式不支持自定义字典参数
        if options.format == "7z", options.dictionaryMB > 0 {
            args.append("-md=\(options.dictionaryMB)m")
        }
        if options.volumeMB > 0 { args.append("-v\(options.volumeMB)m") }
        if !options.password.isEmpty { args.append("-p\(options.password)") }
        // 进度写 stdout，关闭常规输出，避免进度和文件清单混在一起。
        if progress != nil { args.append(contentsOf: ["-bsp1", "-bso0"]) }
        args.append(archive.path)
        args.append(contentsOf: urls.map(\.path))

        let process = Process()
        process.executableURL = tool
        process.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        task?.attach(process)
        do {
            try process.run()
        } catch {
            return RunResult(stdout: "", stderr: error.localizedDescription, code: -1)
        }

        // stderr 在后台收集，避免管道写满导致 7zz 阻塞。
        let errLock = NSLock()
        var errData = Data()
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            errLock.lock(); errData.append(chunk); errLock.unlock()
        }

        var outText = ""
        let outHandle = outPipe.fileHandleForReading
        while true {
            let chunk = outHandle.availableData
            if chunk.isEmpty { break }
            guard let text = String(data: chunk, encoding: .utf8) else { continue }
            outText += text
            if outText.count > 2000 { outText = String(outText.suffix(2000)) }
            if let progress {
                // 进度行形如 "\r 37% 12 + file"，取最后一次出现的百分比。
                if let percent = lastPercent(in: outText) {
                    progress(min(1, max(0, percent / 100)))
                }
            }
        }
        process.waitUntilExit()
        errPipe.fileHandleForReading.readabilityHandler = nil
        errLock.lock(); let finalErr = errData; errLock.unlock()

        let result = RunResult(
            stdout: outText,
            stderr: String(data: finalErr, encoding: .utf8) ?? "",
            code: process.terminationStatus
        )
        if result.ok, progress != nil { progress?(1) }
        if result.ok && options.deleteSource && (task?.isCancelled != true) {
            for url in urls { try? FileManager.default.removeItem(at: url) }
        }
        return result
    }

    private static func lastPercent(in text: String) -> Double? {
        var percent: Double?
        var digits = ""
        for ch in text {
            if ch.isNumber {
                digits.append(ch)
            } else {
                if ch == "%", let value = Double(digits) { percent = value }
                digits.removeAll(keepingCapacity: true)
            }
        }
        return percent
    }

    /// 默认参数压缩：在当前浏览目录生成 `当前目录名.<ext>`
    static func defaultArchiveURL(in directory: URL, ext: String = "7z", baseName: String? = nil) -> URL {
        var base = baseName ?? directory.lastPathComponent
        if base.isEmpty { base = "Archive" }
        return uniqueURL(for: directory.appendingPathComponent("\(base).\(ext)"))
    }

    /// 多个对象去掉「全是同一后缀」时的冗余命名，供压缩对话框默认文件名使用
    static func suggestedBaseName(for urls: [URL], in directory: URL) -> String {
        guard urls.count == 1, let single = urls.first else {
            let name = directory.lastPathComponent
            return name.isEmpty ? "Archive" : name
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: single.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return single.lastPathComponent
        }
        let base = single.deletingPathExtension().lastPathComponent
        return base.isEmpty ? single.lastPathComponent : base
    }

    private static func uniqueURL(for url: URL) -> URL {
        if !FileManager.default.fileExists(atPath: url.path) { return url }
        let ext = url.pathExtension
        let base = (url.lastPathComponent as NSString).deletingPathExtension
        var i = 2
        while true {
            let name = ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)"
            let candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            i += 1
        }
    }

    // MARK: - 解压

    /// 解压（可带进度与取消）。不传 task / progress 时走简单同步流程，行为与旧版一致。
    /// - Parameters:
    ///   - task: 传入后可用 cancel() 终止 7zz
    ///   - progress: 0...1 的进度，回调发生在调用线程（应由调用方放到后台线程）
    /// - Parameter flat: true 时用 `e` 命令忽略包内目录，只把文件落到目标目录；
    ///   文件夹拖拽仍用 `x` 保留原有结构。
    static func extract(_ archive: URL, to directory: URL, password: String = "", paths: [String]? = nil,
                        flat: Bool = false,
                        task: ArchiveTask? = nil, progress: ((Double) -> Void)? = nil) -> RunResult {
        var args: [String] = [flat ? "e" : "x", "-y", "-o\(directory.path)"]
        if !password.isEmpty { args.append("-p\(password)") }
        if let paths, !paths.isEmpty {
            for path in paths { args.append("-i!\(path)") }
        }
        args.append(archive.path)
        guard task != nil || progress != nil else { return run(args) }

        guard let tool = toolURL, FileManager.default.isExecutableFile(atPath: tool.path) else {
            return RunResult(stdout: "", stderr: L("找不到 7zz 工具"), code: -1)
        }
        // 进度写 stdout、关闭常规输出，避免百分比与文件清单混在一起。
        if progress != nil { args.insert(contentsOf: ["-bsp1", "-bso0"], at: 1) }

        let process = Process()
        process.executableURL = tool
        process.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        task?.attach(process)
        do {
            try process.run()
        } catch {
            return RunResult(stdout: "", stderr: error.localizedDescription, code: -1)
        }

        let errLock = NSLock()
        var errData = Data()
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            errLock.lock(); errData.append(chunk); errLock.unlock()
        }

        var outText = ""
        let outHandle = outPipe.fileHandleForReading
        while true {
            let chunk = outHandle.availableData
            if chunk.isEmpty { break }
            guard let text = String(data: chunk, encoding: .utf8) else { continue }
            outText += text
            if outText.count > 2000 { outText = String(outText.suffix(2000)) }
            if let progress, let percent = lastPercent(in: outText) {
                progress(min(1, max(0, percent / 100)))
            }
        }
        process.waitUntilExit()
        errPipe.fileHandleForReading.readabilityHandler = nil
        errLock.lock(); let finalErr = errData; errLock.unlock()

        let result = RunResult(
            stdout: outText,
            stderr: String(data: finalErr, encoding: .utf8) ?? "",
            code: process.terminationStatus
        )
        if result.ok { progress?(1) }
        return result
    }

    /// 解压整个压缩包到临时目录（用于浏览窗口）
    static func extractToTemporary(_ archive: URL, password: String = "") -> URL? {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("XSpace-7z-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let result = extract(archive, to: temp, password: password)
        if result.ok { return temp }
        try? FileManager.default.removeItem(at: temp)
        return nil
    }

    /// 仅解压指定条目到临时目录，返回解压出的真实路径（供双击打开 / 拖放使用）
    static func extractItem(_ archive: URL, path: String, password: String = "") -> URL? {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("XSpace-7z-view", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let session = tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let result = extract(archive, to: session, password: password, paths: [path])
        guard result.ok else { return nil }
        return session.appendingPathComponent(path)
    }
}

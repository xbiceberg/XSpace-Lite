import Foundation
import Darwin

/// 看图助手实例登记表。主程序与助手各自读写同一份文件，用来决定
/// 新图片应该复用已有窗口，还是新开一个窗口（最多 5 个）。
enum ViewerInstanceRegistry {
    static let maxInstances = 5
    static let openNotification = Notification.Name("com.workbuddy.xspace.imageViewer.open")
    static let closeNotification = Notification.Name("com.workbuddy.xspace.imageViewer.close")

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("XSpace", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("imageViewerInstances.json")
    }

    /// 读取登记表并剔除已经退出的进程，顺手把结果写回。
    static func livePIDs() -> [Int] {
        guard let data = try? Data(contentsOf: fileURL),
              let raw = try? JSONDecoder().decode([Int].self, from: data) else { return [] }
        let live = raw.filter { $0 > 0 && kill(pid_t($0), 0) == 0 }
        if live != raw { write(live) }
        return live
    }

    static func register(_ pid: Int) {
        var pids = livePIDs()
        if !pids.contains(pid) { pids.append(pid) }
        write(pids)
    }

    static func unregister(_ pid: Int) {
        write(livePIDs().filter { $0 != pid })
    }

    private static func write(_ pids: [Int]) {
        guard let data = try? JSONEncoder().encode(pids) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

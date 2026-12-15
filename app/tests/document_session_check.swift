import Foundation

@main
struct DocumentSessionCheck {
    static func main() throws {
        let suite = "LiveMark.SessionCheck.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? manager.removeItem(at: root)
        }
        let files = (1...18).map { root.appendingPathComponent("文档\($0).md").resolvingSymlinksInPath() }
        for url in files { try Data("test".utf8).write(to: url) }
        let link = root.appendingPathComponent("link.md")
        try manager.createSymbolicLink(at: link, withDestinationURL: files[1])
        func restore(_ requested: [URL] = []) -> [URL] {
            DocumentSession.restore(excluding: requested, defaults: UserDefaults(suiteName: suite)!)
        }
        defaults.set([files[0].path], forKey: "livemark.recentFiles")
        precondition(restore().isEmpty)
        DocumentSession.save(files + [link, root], active: files[0], defaults: defaults)
        let restored = restore()
        precondition(restored.count == files.count && Set(restored) == Set(files))
        precondition(restored.last == files[0])
        precondition(!restore([link]).contains(files[1]))
        try manager.removeItem(at: files[0])
        precondition(restore().count == files.count - 1)
        DocumentSession.save([files[2]], active: nil, defaults: defaults)
        precondition(restore() == [files[2]])
        DocumentSession.save([], active: nil, defaults: defaults)
        precondition(restore().isEmpty)
        precondition(defaults.stringArray(forKey: "livemark.recentFiles") == [files[0].path])
        print("PASS: 会话独立、前台文档、超过 15 个窗口、路径去重、跳过失效路径、清空会话")
    }
}

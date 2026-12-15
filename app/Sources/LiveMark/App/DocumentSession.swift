import Foundation

/// 只记录正常退出时仍打开的文件。最后一个路径对应下次启动的前台窗口。
enum DocumentSession {
    private static let key = "livemark.openDocuments"

    static func save(_ urls: [URL], active: URL?, defaults: UserDefaults = .standard) {
        var paths = urls.filter(\.isFileURL).map { $0.standardizedFileURL.path }
        if let path = active?.standardizedFileURL.path, paths.contains(path) {
            paths.removeAll { $0 == path }
            paths.append(path)
        }
        defaults.set(paths, forKey: key)
    }

    static func restore(excluding requested: [URL], defaults: UserDefaults = .standard) -> [URL] {
        var seen = Set(requested.map { $0.standardizedFileURL.resolvingSymlinksInPath() })
        let paths = defaults.stringArray(forKey: key) ?? []
        // 从前台向后去重。Finder 指定的文件交给正常打开流程，最后激活。
        return paths.reversed().compactMap { path -> URL? in
            guard path.hasPrefix("/") else { return nil }
            let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
            guard seen.insert(url).inserted,
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  FileManager.default.isReadableFile(atPath: url.path) else { return nil }
            return url
        }.reversed()
    }
}

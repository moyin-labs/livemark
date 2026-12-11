// 用法：swift app/tests/markdown_icon_check.swift /Applications/LiveMark.app 已有文件.md [...]
import AppKit
import CryptoKit
import UniformTypeIdentifiers

struct CheckError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// 将文件图标、类型图标和安装包图标绘制到相同的 sRGB 位图，忽略 TIFF 元数据差异。
func fingerprint(_ image: NSImage) throws -> String {
    let side = 64
    var pixels = Data(count: side * side * 4)
    try pixels.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CheckError(message: "无法创建图标位图")
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        context.flush()
    }
    return SHA256.hash(data: pixels).prefix(12).map { String(format: "%02x", $0) }.joined()
}

func check() throws -> Bool {
    let args = CommandLine.arguments
    guard args.count >= 3 else {
        throw CheckError(message: "用法：\(args[0]) /Applications/LiveMark.app 已有文件.md [...]")
    }
    let app = URL(fileURLWithPath: args[1]).standardizedFileURL.resolvingSymlinksInPath()
    let existing = args.dropFirst(2).map { URL(fileURLWithPath: $0).standardizedFileURL }
    guard existing.contains(where: { $0.pathExtension.lowercased() == "md" }) else {
        throw CheckError(message: "至少需要一份已有的 .md 文件")
    }
    guard let bundle = Bundle(url: app), bundle.bundleIdentifier == "com.ainativelab.livemark",
          let documents = bundle.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]],
          let markdown = documents.first(where: { ($0["LSItemContentTypes"] as? [String])?.contains("net.daringfireball.markdown") == true }),
          let name = markdown["CFBundleTypeIconFile"] as? String,
          let resource = bundle.resourceURL?.appendingPathComponent(name),
          let icon = NSImage(contentsOf: resource) else {
        throw CheckError(message: "无法从指定的 LiveMark 安装包读取 Markdown 文稿图标：\(app.path)")
    }
    let expected = try fingerprint(icon)
    let workspace = NSWorkspace.shared
    print("系统", ProcessInfo.processInfo.operatingSystemVersionString)
    print("目标应用", app.path, bundle.infoDictionary?["CFBundleShortVersionString"] ?? "")
    print("安装包图标", expected, resource.lastPathComponent)
    if let word = workspace.urlForApplication(withBundleIdentifier: "com.microsoft.Word") {
        print("Word", word.path, Bundle(url: word)?.infoDictionary?["CFBundleShortVersionString"] ?? "")
        if let text = NSImage(contentsOf: word.appendingPathComponent("Contents/Resources/TEXT.icns")) {
            print("Word TEXT.icns", try fingerprint(text))
        }
    }
    for id in ["net.daringfireball.markdown", "public.markdown"] {
        if let type = UTType(id) {
            print("类型图标", id, try fingerprint(workspace.icon(for: type)))
        } else {
            print("类型未注册", id)
        }
    }

    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: temp) }
    var files = existing
    for ext in ["md", "markdown", "mdown", "mkd"] {
        let url = temp.appendingPathComponent("new.\(ext)")
        try Data().write(to: url)
        files.append(url)
        let candidates = UTType.types(tag: ext, tagClass: .filenameExtension, conformingTo: nil)
        print("扩展名候选", ext, candidates.map(\.identifier).joined(separator: ", "))
    }
    var passed = true
    for file in files {
        let values = try file.resourceValues(forKeys: [.contentTypeKey, .isRegularFileKey])
        guard values.isRegularFile == true else { throw CheckError(message: "不是普通文件：\(file.path)") }
        let handler = workspace.urlForApplication(toOpen: file)?.standardizedFileURL.resolvingSymlinksInPath()
        let actual = try fingerprint(workspace.icon(forFile: file.path))
        print("文件", file.path, "\n  类型", values.contentType?.identifier ?? "未知",
              "\n  默认应用", handler?.path ?? "未知", "\n  文件图标", actual)
        if file.pathExtension.lowercased() == "md", handler?.path != app.path || actual != expected { passed = false }
    }
    return passed
}

do {
    let passed = try check()
    print(passed ? "PASS：已有及新建 .md 的默认应用路径和实际文件图标均匹配。" : "FAIL：至少一份 .md 的默认应用路径或实际文件图标不匹配。")
    exit(passed ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(2)
}

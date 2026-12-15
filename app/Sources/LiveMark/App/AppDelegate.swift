import AppKit
import UniformTypeIdentifiers
import Sparkle
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    private var controllers: [MainWindowController] = []
    private var openingURLs: [URL] = []
    private var checkingTermination = false
    private var closingOtherDocuments = false
    private var launched = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        let iconName = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? "AppIcon"
        let iconResource = (iconName as NSString).deletingPathExtension
        if let iconURL = Bundle.main.url(forResource: iconResource, withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        MainMenu.install(updater: updater)
        ThemeManager.applyNativeAppearance()
        NSWindow.allowsAutomaticWindowTabbing = false
        for url in DocumentSession.restore(excluding: openingURLs) {
            createDocument(url: url, restoring: true)
        }
        for url in openingURLs { openDocument(url) }
        openingURLs.removeAll()
        if controllers.isEmpty { createDocument() }
    }
    @discardableResult func createDocument(url: URL? = nil, restoring: Bool = false) -> MainWindowController {
        let previous = NSApp.mainWindow ?? controllers.last?.window
        let controller = MainWindowController()
        controllers.append(controller)
        if let previous, let window = controller.window {
            window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY))
        }
        controller.showAndActivate()
        if let url { controller.openDocument(at: url, restoring: restoring) }
        return controller
    }
    func forget(_ controller: MainWindowController) { controllers.removeAll { $0 === controller } }
    func canCloseOtherDocuments(keeping current: MainWindowController) -> Bool {
        !closingOtherDocuments && !checkingTermination && controllers.count > 1 && controllers.contains(current)
    }
    func closeOtherDocuments(keeping current: MainWindowController) {
        guard canCloseOtherDocuments(keeping: current) else { return }
        closingOtherDocuments = true
        var pending = controllers.filter { $0 !== current }.makeIterator()
        func closeNext() {
            while controllers.contains(current), let other = pending.next() {
                guard controllers.contains(other) else { continue }
                other.requestClose { closed in
                    if closed { closeNext() }
                    else { self.closingOtherDocuments = false }
                }
                return
            }
            closingOtherDocuments = false
        }
        closeNext()
    }
    func isBusyWithFile(at url: URL) -> Bool {
        controllers.contains { $0.editorViewController.isBusyWithFile(at: url) }
    }
    func fileWasRenamed(from oldURL: URL, to newURL: URL) {
        MainMenu.renameRecent(from: oldURL, to: newURL)
        for controller in controllers { controller.editorViewController.fileWasRenamed(from: oldURL, to: newURL) }
    }
    func openDocument(_ url: URL) {
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        if let existing = controllers.first(where: { $0.editorViewController.hasDocument(at: canonical) }) {
            existing.showAndActivate()
            if existing.window?.representedURL?.standardizedFileURL.resolvingSymlinksInPath() == canonical {
                MainMenu.noteRecent(canonical)
            }
            return
        }
        createDocument(url: canonical)
    }
    @objc func newDocument(_ sender: Any?) { createDocument() }
    @objc func selectAllDocument(_ sender: Any?) {
        if let controller = NSApp.keyWindow?.windowController as? MainWindowController,
           controller.editorViewController.isWebViewFocused {
            controller.editorViewController.command("selectAll")
        } else {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: sender)
        }
    }
    @objc func openDocumentPanel(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = supportedTextTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { openDocument(url) }
    }
    @objc func openRecent(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { openDocument(URL(fileURLWithPath: path)) }
    }
    private var recentFolderPaths: [String] {
        get { UserDefaults.standard.stringArray(forKey: "livemark.recentFolders") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "livemark.recentFolders") }
    }
    func noteRecentFolder(_ url: URL) {
        let path = url.standardizedFileURL.path
        recentFolderPaths = [path] + recentFolderPaths.filter { $0 != path }.prefix(4)
    }
    @objc private func openRecentFolder(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        do {
            guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "该路径已不是文件夹。", NSFilePathErrorKey: path])
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
            return
        }
        let controller = NSApp.mainWindow?.windowController as? MainWindowController ?? controllers.last ?? createDocument()
        controller.showAndActivate()
        controller.editorViewController.openFolder(at: url)
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        // 最近文档与窗口列表由AppKit生成，避免重复拼接系统菜单。
        let menu = NSMenu()
        let urls = recentFolderPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        for url in urls {
            let name = url.lastPathComponent
            let title = urls.filter { $0.lastPathComponent == name }.count > 1 ? (url.path as NSString).abbreviatingWithTildeInPath : name
            // Dock 可能省略自定义菜单项的 image，文件夹符号随标题一起显示。
            let item = menu.addItem(withTitle: "🗂️  \(title)", action: #selector(openRecentFolder(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url.path
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        for (title, action) in [("新建", #selector(newDocument(_:))), ("打开…", #selector(openDocumentPanel(_:)))] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
        }
        return menu
    }
    func applyTheme(_ name: String) {
        guard ThemeManager.names.contains(name) else { return }
        ThemeManager.current = name
        ThemeManager.applyNativeAppearance()
        for controller in controllers { controller.editorViewController.bridge.callHandler("app.setTheme", data: .object(["theme": .string(name)])) }
    }
    func applyFont(_ name: String) {
        guard FontManager.names.contains(name) else { return }
        FontManager.current = name
        for controller in controllers { controller.editorViewController.bridge.callHandler("app.setFont", data: .object(["font": .string(name)])) }
    }
    // 未命名窗口由本应用创建，不交给仅用于最近文档记录的NSDocumentController。
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            if let existing = controllers.last { existing.showAndActivate() }
            else { createDocument() }
        }
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !controllers.isEmpty else {
            DocumentSession.save([], active: nil)
            return .terminateNow
        }
        if checkingTermination || closingOtherDocuments { return .terminateCancel }
        checkingTermination = true
        let pending = controllers
        // 后台安装更新时 mainWindow 可能为空，仍按窗口前后顺序选择文档。
        let active = (sender.mainWindow?.windowController as? MainWindowController)
            ?? sender.orderedWindows.compactMap { $0.windowController as? MainWindowController }.first
        func confirm(_ index: Int) {
            guard index < pending.count else {
                // 等所有保存对话框完成后再读取路径，包括退出时才首次保存的文档。
                DocumentSession.save(controllers.compactMap { $0.editorViewController.sessionURL },
                                     active: active?.editorViewController.sessionURL)
                checkingTermination = false
                sender.reply(toApplicationShouldTerminate: true)
                return
            }
            pending[index].editorViewController.confirmClose { allow in
                if allow { confirm(index + 1) }
                else { self.checkingTermination = false; sender.reply(toApplicationShouldTerminate: false) }
            }
        }
        confirm(0)
        return .terminateLater
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if !launched { openingURLs.append(contentsOf: urls); return }
        for url in urls { openDocument(url) }
    }
}

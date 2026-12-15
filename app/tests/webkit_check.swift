import AppKit
import WebKit

final class Runner: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    var webView: WKWebView!
    var window: NSWindow!
    var ready = false
    let resources = ResourceHandler()
    func start() {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(self, name: "livemark")
        configuration.setURLSchemeHandler(resources, forURLScheme: "livemark-resource")
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1120, height: 760), configuration: configuration)
        webView.navigationDelegate = self
        window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        let entry = root.appendingPathComponent("app/Sources/LiveMark/Resources/WebKernel/index.html")
        webView.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { fputs("WKWebView test timed out\n", stderr); exit(1) }
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["name"] as? String == "app.ready", !ready else { return }
        ready = true
        runChecks()
    }
    func runChecks() {
        let fixture = root.appendingPathComponent("app/tests/fixtures/ui_fixture.md")
        resources.root = fixture.deletingLastPathComponent()
        let text = (try? String(contentsOf: fixture, encoding: .utf8)) ?? ""
        let script = """
        await window.__livemark.handlers.get('file.read')({content, path, documentID:'wk-test', generation:1});
        await new Promise(resolve => setTimeout(resolve, 1500));
        const pm = document.querySelector('.ProseMirror');
        const image = pm.querySelector('.image-wrapper img');
        const diagramLabels = pm.querySelectorAll('.visual-result svg foreignObject p');
        const before = await window.__livemark.handlers.get('file.save')();
        const results = {
          renderer: !!pm,
          tables: pm.querySelectorAll('table tr').length === 2,
          tasks: pm.querySelectorAll('li.task-item').length === 2,
          formula: !!pm.querySelector('.katex'),
          diagram: !!pm.querySelector('.visual-result svg'),
          diagramLabelPosition: diagramLabels.length > 0 &&
            Array.from(diagramLabels).every(label => getComputedStyle(label).position === 'static'),
          localImage: !!image && image.complete && image.naturalWidth > 0,
          untouched: before.content === content && before.dirty === false
        };
        pm.querySelector('li.task-item input').click();
        results.taskSave = (await window.__livemark.handlers.get('file.save')()).content.includes('[x] 待办任务');
        await window.__livemark.handlers.get('editor.command')({command:'undo'});
        results.undoClean = (await window.__livemark.handlers.get('file.save')()).dirty === false;
        await window.__livemark.handlers.get('file.read')({content:'', path:'', documentID:'wk-new', generation:1});
        await window.__livemark.handlers.get('editor.command')({command:'undo'});
        results.historyIsolation = (await window.__livemark.handlers.get('file.save')()).content === '';
        const options = ['enable_text_wrap', 'enable_page_preview', 'enable_spell_check', 'enable_auto_indent'];
        const fields = ['title', 'author', 'subject', 'summary', 'date', 'language', 'edition', 'publisher', 'series'];
        const codes = names => names.map(name => '`' + name + '`').join('/');
        const rules = [
          '| # | 功能 | 选项 | 文稿属性 | 说明 | 备注 | 优先级 | 状态 |',
          '| --- | --- | --- | --- | --- | --- | --- | --- |',
          '| 1 | 编辑 | ' + codes(options) + ' | ' + codes(['page_width', 'page_height', 'page_margin']) + ' | 页面设置 | 使用默认值 | 中 | 可用 |',
          '| 2 | 导出 | `export_metadata` | ' + codes(fields.map(f => 'document_' + f)) + ' | 文件信息 | 包含九项 | 低 | 可用 |'
        ].join('\\n');
        await window.__livemark.handlers.get('file.read')({content:rules, path:'', documentID:'wk-table', generation:1});
        for (const [mode, selector] of [['live', '.ProseMirror'], ['preview', '#preview']]) {
          await window.__livemark.handlers.get('editor.command')({command:mode});
          await new Promise(resolve => setTimeout(resolve, 250));
          const wrapper = document.querySelector(selector + ' .tableWrapper');
          const fields = wrapper.querySelector('table').rows[1].cells[2].querySelectorAll('code');
          results[mode + 'TableWrap'] = wrapper.scrollWidth <= wrapper.clientWidth + 1 &&
            fields.length === options.length &&
            fields[3].getBoundingClientRect().bottom > fields[0].getBoundingClientRect().bottom;
        }
        const hasStripes = table => {
          const [header, ...rows] = table.rows;
          const color = el => table.ownerDocument.defaultView.getComputedStyle(el).backgroundColor;
          return color(header.cells[0]) === 'rgb(218, 218, 218)' && rows.length >= 2 &&
            rows.every((row, i) => color(row) === (i % 2 ? 'rgb(232, 231, 231)' : 'rgba(0, 0, 0, 0)'));
        };
        results.previewStripes = hasStripes(document.querySelector('#preview table'));
        const exported = await window.__livemark.handlers.get('export.requestHtml')({standalone:true});
        const frame = document.createElement('iframe');
        const loaded = new Promise(resolve => frame.onload = resolve);
        frame.srcdoc = exported.html;
        document.body.appendChild(frame);
        await loaded;
        results.exportStripes = hasStripes(frame.contentDocument.querySelector('article table'));
        frame.remove();

        const command = name => window.__livemark.handlers.get('editor.command')({command:name});
        await command('live');
        const table = pm.querySelector('table');
        results.liveStripes = hasStripes(table);
        pm.focus();
        getSelection().collapse(table.rows[1].cells[0].querySelector('p'), 0);
        await new Promise(resolve => setTimeout(resolve, 80));
        await command('table.rowAfter');
        results.insertRowStripes = table.rows.length === 4 && hasStripes(table);
        await command('table.deleteRow');
        results.deleteRowStripes = table.rows.length === 3 && hasStripes(table);
        const tools = document.getElementById('table-tools');
        const find = document.getElementById('find-bar');
        const pane = document.getElementById('writing-pane');
        const toolsBelowFind = () => {
          const bar = find.getBoundingClientRect(), toolbar = tools.getBoundingClientRect();
          return bar.height > 0 && toolbar.height > 0 && toolbar.top >= bar.bottom &&
            toolbar.bottom <= pane.getBoundingClientRect().bottom;
        };
        const initialTop = tools.getBoundingClientRect().top;
        await command('find');
        results.tableToolsBelowFind = toolsBelowFind();
        document.getElementById('find-replace-toggle').click();
        results.tableToolsBelowReplace = toolsBelowFind();
        document.getElementById('find-close').click();
        results.tableToolsRestored = find.hidden && !tools.hidden &&
          tools.getBoundingClientRect().top === initialTop;
        return results;
        """
        webView.callAsyncJavaScript(script, arguments: ["content": text, "path": fixture.path], in: nil, in: .page) { result in
            switch result {
            case .success(let value):
                guard let checks = value as? [String: Bool] else { print("Unexpected test result: \(value)"); exit(1) }
                let data = try! JSONSerialization.data(withJSONObject: checks, options: [.prettyPrinted, .sortedKeys])
                try? data.write(to: self.root.appendingPathComponent("app/.build/ui_validation/webkit_results.json"))
                print(String(data: data, encoding: .utf8)!)
                exit(checks.values.allSatisfy { $0 } ? 0 : 1)
            case .failure(let error): print("WKWebView error: \(error)"); exit(1)
            }
        }
    }
}
@main struct Main {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let runner = Runner()
        runner.start()
        application.run()
        withExtendedLifetime(runner) {}
    }
}

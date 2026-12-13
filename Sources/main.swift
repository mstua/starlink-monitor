import Cocoa
import WebKit

// Світло · Гайсинський район — маленький віджет графіка відключень (дані з svitlo.live)

let sourceURL = URL(string: "https://svitlo.live/gaysinskiy-rayon")!
let refreshInterval: TimeInterval = 15 * 60

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    var panel: NSPanel!
    var view: WKWebView!
    var fetcher: WKWebView!
    var statusItem: NSStatusItem!
    var timer: Timer?
    var extractJS = ""
    var retries = 0
    let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ note: Notification) {
        if CommandLine.arguments.contains("--selftest") {
            let ok = Bundle.main.url(forResource: "widget", withExtension: "html") != nil
                && Bundle.main.url(forResource: "extract", withExtension: "js") != nil
            print(ok ? "selftest ok" : "selftest: resources missing")
            exit(ok ? 0 : 1)
        }
        if let u = Bundle.main.url(forResource: "extract", withExtension: "js"),
           let s = try? String(contentsOf: u, encoding: .utf8) { extractJS = s }

        buildStatusItem()
        buildPanel()
        buildFetcher()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: вікно
    func buildPanel() {
        let rect = NSRect(x: 0, y: 0, width: 370, height: 280)
        panel = NSPanel(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Світло · Гайсинський р-н"
        panel.isFloatingPanel = defaults.object(forKey: "onTop") as? Bool ?? true
        panel.level = panel.isFloatingPanel ? .floating : .normal
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 320, height: 250)
        panel.delegate = self
        panel.setFrameAutosaveName("SvitloPanel")
        if !panel.setFrameUsingName("SvitloPanel") {
            if let scr = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: scr.maxX - rect.width - 20, y: scr.maxY - rect.height - 20))
            }
        }

        let cfg = WKWebViewConfiguration()
        let uc = WKUserContentController()
        ["status", "queue", "refresh"].forEach { uc.add(self, name: $0) }
        cfg.userContentController = uc
        view = WKWebView(frame: rect, configuration: cfg)
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = self
        view.autoresizingMask = [.width, .height]
        panel.contentView = view
        if let u = Bundle.main.url(forResource: "widget", withExtension: "html") {
            let html = (try? String(contentsOf: u, encoding: .utf8)) ?? "<p>widget.html не знайдено</p>"
            view.loadHTMLString(html, baseURL: URL(string: "https://svitlo-widget.local/"))
        }
        panel.orderFrontRegardless()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); return false }

    // MARK: рядок меню
    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "⚡ 5.2"
        let m = NSMenu()
        m.addItem(withTitle: "Показати віджет", action: #selector(showPanel), keyEquivalent: "s")
        let top = NSMenuItem(title: "Поверх усіх вікон", action: #selector(toggleTop(_:)), keyEquivalent: "t")
        top.state = (defaults.object(forKey: "onTop") as? Bool ?? true) ? .on : .off
        m.addItem(top)
        m.addItem(withTitle: "Оновити зараз", action: #selector(refresh), keyEquivalent: "r")
        m.addItem(withTitle: "Відкрити svitlo.live", action: #selector(openSite), keyEquivalent: "o")
        m.addItem(.separator())
        m.addItem(withTitle: "Вийти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        m.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        statusItem.menu = m
    }

    @objc func showPanel() { panel.orderFrontRegardless(); NSApp.activate(ignoringOtherApps: true) }
    @objc func openSite() { NSWorkspace.shared.open(sourceURL) }
    @objc func toggleTop(_ item: NSMenuItem) {
        let on = item.state != .on
        item.state = on ? .on : .off
        defaults.set(on, forKey: "onTop")
        panel.isFloatingPanel = on
        panel.level = on ? .floating : .normal
    }

    // MARK: завантаження даних
    func buildFetcher() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        fetcher = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 2000), configuration: cfg)
        fetcher.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        fetcher.navigationDelegate = self
    }

    @objc func refresh() {
        retries = 0
        var req = URLRequest(url: sourceURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 30
        fetcher.load(req)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === view { pushCached(error: nil); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.extract() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { if webView === fetcher { failed() } }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { if webView === fetcher { failed() } }

    func failed() { pushCached(error: "Немає зв'язку з svitlo.live") }

    func extract() {
        fetcher.evaluateJavaScript(extractJS) { [weak self] result, _ in
            guard let self = self else { return }
            guard let s = result as? String, let data = s.data(using: .utf8),
                  let tables = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !tables.isEmpty else {
                if self.retries < 2 {
                    self.retries += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.extract() }
                } else { self.pushCached(error: "Не вдалося прочитати графік") }
                return
            }
            self.store(tables)
        }
    }

    func store(_ tables: [[String: Any]]) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let cal = Calendar.current
        var fallbackDays = [f.string(from: Date()), f.string(from: cal.date(byAdding: .day, value: 1, to: Date())!)]
        var sched: [String: [String: [Int]]] = [:]
        for t in tables {
            var day = t["date"] as? String
            if day == nil { day = fallbackDays.isEmpty ? nil : fallbackDays.removeFirst() }
            guard let d = day, let rows = t["rows"] as? [String: [Int]] else { continue }
            var clean: [String: [Int]] = [:]
            for (q, arr) in rows where arr.contains(where: { $0 != -1 }) { clean[q] = arr }
            if !clean.isEmpty { sched[d, default: [:]].merge(clean) { _, new in new } }
        }
        guard !sched.isEmpty, let json = try? JSONSerialization.data(withJSONObject: sched),
              let js = String(data: json, encoding: .utf8) else { pushCached(error: "Графік на сайті порожній"); return }
        let tf = DateFormatter(); tf.dateFormat = "dd.MM HH:mm"
        defaults.set(js, forKey: "sched")
        defaults.set(tf.string(from: Date()), forKey: "updated")
        pushCached(error: nil)
    }

    func pushCached(error: String?) {
        let js = defaults.string(forKey: "sched") ?? "{}"
        let upd = defaults.string(forKey: "updated") ?? ""
        func q(_ s: String) -> String {
            let d = try! JSONSerialization.data(withJSONObject: [s])
            let a = String(data: d, encoding: .utf8)!
            return String(a.dropFirst().dropLast())
        }
        let qu = defaults.string(forKey: "queue") ?? "5.2"
        let call = "try{window.setSchedule && window.setSchedule(\(q(js)), \(q(upd)), \(error.map(q) ?? "null"), \(q(qu)))}catch(e){var u=document.getElementById('upd');u.className='warn';u.textContent='Помилка оновлення: '+e.message}; 0"
        view?.evaluateJavaScript(call) { [weak self] _, err in
            if let err = err {
                let msg = (err as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? err.localizedDescription
                self?.view.evaluateJavaScript("document.getElementById('upd').textContent = \(q("Swift: " + msg))", completionHandler: nil)
            }
        }
    }

    // MARK: повідомлення від віджета
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "status": statusItem.button?.title = (message.body as? String) ?? ""
        case "refresh": refresh()
        case "queue": if let v = message.body as? String { defaults.set(v, forKey: "queue") }
        default: break
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

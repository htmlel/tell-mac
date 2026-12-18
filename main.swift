// Tell: Google Messages for web in its own Mac window, with Mac notifications and a Dock badge.
import AppKit
import WebKit
import UserNotifications

let home = URL(string: "https://messages.google.com/web/conversations")!

// Runs in the page before Google's code. A WKWebView has no web notifications, so this stands in for
// window.Notification and hands each one to the app; __tellClick passes a click on the Mac banner back to the page.
let bridge = """
(() => {
  const page = Math.random().toString(36).slice(2), live = new Map();
  let count = 0;
  class TellNotification extends EventTarget {
    static permission = 'granted';
    static requestPermission(cb) { if (cb) cb('granted'); return Promise.resolve('granted'); }
    constructor(title, options = {}) {
      super();
      Object.assign(this, options, { title, id: page + '-' + ++count });
      live.set(this.id, this);
      if (live.size > 50) live.delete(live.keys().next().value);
      window.webkit.messageHandlers.notify.postMessage({ id: this.id, title: String(title), body: String(options.body || '') });
    }
    close() { live.delete(this.id); }
  }
  for (const e of ['click', 'close', 'error', 'show'])
    Object.defineProperty(TellNotification.prototype, 'on' + e, {
      get() { return this['_on' + e] || null; },
      set(f) { this.removeEventListener(e, this['_on' + e]); this['_on' + e] = f; if (f) this.addEventListener(e, f); },
    });
  window.Notification = TellNotification;
  window.__tellClick = id => { const n = live.get(id); live.delete(id); if (n) n.dispatchEvent(new Event('click')); };
  // Pages may ask the permissions API instead of Notification.permission
  const query = navigator.permissions && navigator.permissions.query.bind(navigator.permissions);
  if (query) navigator.permissions.query = d => d && d.name === 'notifications' ? Promise.resolve({ state: 'granted', onchange: null }) : query(d);
})();
"""

// Links that leave Google open in the default browser; Google's own pages (pairing, sign-in) stay in the window.
func isExternal(_ url: URL) -> Bool {
    let host = url.host ?? ""
    return !(host == "google.com" || host.hasSuffix(".google.com"))
}

// A file name that is not taken in dir: "cat.jpg", then "cat 2.jpg", "cat 3.jpg", ...
func freeName(_ name: String, in dir: URL) -> URL {
    let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
    var url = dir.appendingPathComponent(name), n = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"); n += 1
    }
    return url
}

// The login code in a text ("Your code is 123456", "G-123456 is your verification code", "123 456"), digits only.
// shortcut: English keywords only and digit codes only; add words or letter codes when a real text is missed.
func loginCode(in text: String) -> String? {
    guard text.range(of: #"\b(code|otp|passcode|password|pin|verification|verify)\b"#, options: [.regularExpression, .caseInsensitive]) != nil,
          // 4 to 8 digits or 3+3, not part of a longer number, a phone number or a price
          let r = text.range(of: #"(?<![\d$])(?<!\d[- ])(\d{3}[- ]\d{3}|\d{4,8})(?![- ]?\d)"#, options: .regularExpression) else { return nil }
    return text[r].filter(\.isNumber)
}

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, UNUserNotificationCenterDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var testing = false, last: [String: String]?
    var saving: [WKDownload: URL] = [:]
    // Messages that arrived while Tell was in the background
    var unread = 0 { didSet { NSApp.dockTile.badgeLabel = unread > 0 ? "\(unread)" : nil } }

    func makeWeb() -> WKWebView {
        let c = WKWebViewConfiguration()
        c.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15" // Google turns away browsers it does not know
        c.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(self, name: "notify")
        return WKWebView(frame: .zero, configuration: c)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = menu()
        web = makeWeb()
        web.navigationDelegate = self
        web.uiDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Tell"
        window.isReleasedWhenClosed = false // closing only hides it: Tell keeps running so messages still notify
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("main")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, error in
            if !ok { NSLog("Tell: notifications are off (%@)", error?.localizedDescription ?? "not allowed in System Settings") }
        }
        web.load(URLRequest(url: home))
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }

    func applicationDidBecomeActive(_ note: Notification) {
        unread = 0
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    func menu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, _ key: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.keyEquivalentModifierMask = mods; return i
        }
        let menus: [(String, [NSMenuItem])] = [
            ("Tell", [item("Hide Tell", #selector(NSApplication.hide(_:)), "h"), .separator(), item("Quit Tell", #selector(NSApplication.terminate(_:)), "q")]),
            // Without an Edit menu, copy and paste shortcuts do nothing in the page
            ("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                      item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")]),
            ("View", [item("Reload", #selector(WKWebView.reload(_:)), "r")]),
            ("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Close", #selector(NSWindow.performClose(_:)), "w")]),
        ]
        let bar = NSMenu()
        for (title, items) in menus {
            let top = NSMenuItem(), sub = NSMenu(title: title)
            items.forEach(sub.addItem)
            top.submenu = sub
            bar.addItem(top)
        }
        return bar
    }

    // MARK: Notifications

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: String], let id = m["id"] else { return }
        last = m
        if testing { return }
        let c = UNMutableNotificationContent()
        c.title = m["title"] ?? ""
        c.body = m["body"] ?? ""
        c.sound = .default
        if let code = loginCode(in: c.body) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
            c.subtitle = "Copied \(code)"
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
        if !NSApp.isActive { unread += 1 }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound, .list])
    }

    // A click on a banner opens the saved file, or shows the window and lets the page jump to that chat
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = response.notification.request.identifier
        DispatchQueue.main.async {
            if id.hasPrefix("/") {
                NSWorkspace.shared.open(URL(fileURLWithPath: id))
            } else {
                self.window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                self.web.callAsyncJavaScript("__tellClick(id)", arguments: ["id": id], in: nil, in: .page) { _ in }
            }
            done()
        }
    }

    // MARK: Links, attachments, downloads

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload { return decisionHandler(.download) }
        if action.navigationType == .linkActivated, let url = action.request.url, isExternal(url) {
            NSWorkspace.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    // Links that ask for a new window go to the default browser
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme) { NSWorkspace.shared.open(url) }
        return nil
    }

    // The attach button
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let url = freeName(suggestedFilename, in: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        saving[download] = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = saving.removeValue(forKey: download) else { return }
        let c = UNMutableNotificationContent()
        c.title = "Saved to Downloads"
        c.body = url.lastPathComponent
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: url.path, content: c, trigger: nil))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        saving[download] = nil
        NSAlert(error: error).beginSheetModal(for: window)
    }

    // MARK: Self-test (build.sh runs it)

    func selftest() {
        precondition(isExternal(URL(string: "https://example.com/a")!) && isExternal(URL(string: "https://evilgoogle.com")!))
        precondition(!isExternal(home) && !isExternal(URL(string: "https://accounts.google.com/signin")!))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tell-selftest-\(getpid())")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        precondition(freeName("cat.jpg", in: dir).lastPathComponent == "cat.jpg")
        for n in ["cat.jpg", "cat 2.jpg", "notes"] { FileManager.default.createFile(atPath: dir.appendingPathComponent(n).path, contents: nil) }
        precondition(freeName("cat.jpg", in: dir).lastPathComponent == "cat 3.jpg" && freeName("notes", in: dir).lastPathComponent == "notes 2")
        try? FileManager.default.removeItem(at: dir)

        for (text, code) in [("Your verification code is 123456. It expires in 10 minutes.", "123456"), ("G-482913 is your Google verification code.", "482913"),
                             ("Use code 123 456 to sign in", "123456"), ("Your PIN: 4821", "4821"), ("Meet at 1230 tomorrow?", nil),
                             ("Call 555-123-4567 about the code", nil), ("Promo code SAVE, $1500 off", nil), ("Account 123456789 verify now", nil)] as [(String, String?)] {
            precondition(loginCode(in: text) == code, "login code in: \(text)")
        }

        // The page makes a notification the way a site would; it must reach the app, and a click must get back to the page
        testing = true
        let w = makeWeb()
        func wait(_ what: String, _ done: () -> Bool) {
            let end = Date() + 10
            while !done() { precondition(Date() < end, "selftest timed out: \(what)"); RunLoop.main.run(until: Date() + 0.05) }
        }
        w.loadHTMLString("""
            <script>
            const ok = Notification.permission === 'granted' && 'Notification' in window;
            new Notification(ok ? 'Ann' : 'no permission', { body: 'hi', tag: 't' }).onclick = () => document.title = 'clicked';
            </script>
            """, baseURL: nil)
        wait("notification from the page") { last != nil }
        precondition(last?["title"] == "Ann" && last?["body"] == "hi")
        w.callAsyncJavaScript("__tellClick(id)", arguments: ["id": last!["id"]!], in: nil, in: .page) { _ in }
        wait("click back to the page") { w.title == "clicked" }
        print("selftest ok")
    }
}

let delegate = App()
if CommandLine.arguments.contains("--selftest") { delegate.selftest(); exit(0) }
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()

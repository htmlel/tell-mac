// Tell: Google Messages for web in its own Mac window, with Mac notifications you can answer, a Dock badge and settings.
import AppKit
import SwiftUI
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
  // A reply typed on a Mac banner: open that chat, put the text in the box, send it. Says 'sent', 'typed' (in the box, not sent) or 'nobox'.
  // It only sends when the open chat is surely the sender's: the chat's row in the list (the link to this address) has to carry the name.
  window.__tellReply = async (id, title, text, patience = 5000) => {
    const pause = ms => new Promise(r => setTimeout(r, ms));
    const right = () => { const row = document.querySelector('a[href="' + location.pathname + '"]'); return !!title && !!row && row.textContent.includes(title); };
    const box = () => document.querySelector('textarea');
    window.__tellClick(id);
    for (const end = Date.now() + patience; Date.now() < end && !(right() && box());) await pause(100);
    await pause(patience / 8);   // let the page finish changing chats
    const b = box();
    if (!b) return 'nobox';
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(b, text);
    b.dispatchEvent(new Event('input', { bubbles: true }));
    await pause(200);
    if (!right() || box() !== b) return 'typed';
    const send = document.querySelector('[data-e2e-send-text-button], mws-message-send-button button, button.send-button, button[aria-label^="Send"]');
    if (send) send.click();
    else b.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
    await pause(500);
    return b.isConnected && b.value === text ? 'typed' : 'sent';
  };
  // Settings > Hide scroll bars. A sheet made in script is not stopped by the page's own style rules.
  const bars = new CSSStyleSheet();
  bars.replaceSync('*{scrollbar-width:none}::-webkit-scrollbar{display:none}');
  window.__tellScrollBars = show => { document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== bars).concat(show ? [] : [bars]); };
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

// MARK: Settings (Tell > Settings…)

let defaults = UserDefaults.standard
let sounds = ["Default", "None"] + ((try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? [])
    .map { ($0 as NSString).deletingPathExtension }.sorted()

// Where saved pictures and files go: the chosen folder while it exists, else Downloads.
func downloadsFolder() -> URL {
    let chosen = defaults.string(forKey: "downloads") ?? ""
    var isDir: ObjCBool = false
    if !chosen.isEmpty, FileManager.default.fileExists(atPath: chosen, isDirectory: &isDir), isDir.boolValue { return URL(fileURLWithPath: chosen) }
    return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
}

func notificationSound() -> UNNotificationSound? {
    switch defaults.string(forKey: "sound") ?? "Default" {
    case "None": nil
    case "Default": .default
    case let name: UNNotificationSound(named: UNNotificationSoundName(name + ".aiff"))
    }
}

struct SettingsView: View {
    @AppStorage("sound") var sound = "Default"
    @AppStorage("autoCopy") var autoCopy = true
    @AppStorage("badge") var badge = true
    @AppStorage("bounce") var bounce = false
    @AppStorage("downloads") var downloads = ""
    @AppStorage("onTop") var onTop = false
    @AppStorage("hideScrollBars") var hideScrollBars = false

    var body: some View {
        Form {
            Section("Notifications") {
                Picker("Sound", selection: $sound) { ForEach(sounds, id: \.self) { Text($0) } }
                    .onChange(of: sound) { NSSound(named: sound)?.play() }
                Toggle("Copy login codes automatically", isOn: $autoCopy)
                Text("Each code's notification also has a Copy Code button.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Dock") {
                Toggle("Show unread messages on the Dock icon", isOn: $badge)
                Toggle("Bounce the Dock icon for a new message", isOn: $bounce)
            }
            Section("Downloads") {
                LabeledContent("Save files to") {
                    Text(downloadsFolder().lastPathComponent)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
                        if panel.runModal() == .OK, let url = panel.url { downloads = url.path }
                    }
                }
            }
            Section("Window") {
                Toggle("Keep the window on top", isOn: $onTop)
                Toggle("Hide scroll bars", isOn: $hideScrollBars)
            }
        }
        .formStyle(.grouped).frame(width: 440).fixedSize()
    }
}

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, UNUserNotificationCenterDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var testing = false, last: [String: String]?
    var saving: [WKDownload: URL] = [:]
    // Messages that arrived while Tell was in the background
    var unread = 0 { didSet { apply() } }
    var settings: NSWindow?
    var barsShown: Bool?   // what the page was last told about its scroll bars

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
        web.pageZoom = defaults.double(forKey: "zoom")
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.apply() }
        apply()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [], textInputButtonTitle: "Send", textInputPlaceholder: "Message")
        let copy = UNNotificationAction(identifier: "copy", title: "Copy Code", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "message", actions: [reply], intentIdentifiers: []),
                                          UNNotificationCategory(identifier: "code", actions: [copy, reply], intentIdentifiers: [])])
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

    // Settings take effect at once: this runs whenever one changes
    func apply() {
        window?.level = defaults.bool(forKey: "onTop") ? .floating : .normal
        NSApp.dockTile.badgeLabel = unread > 0 && defaults.bool(forKey: "badge") ? "\(unread)" : nil
        let show = !defaults.bool(forKey: "hideScrollBars")
        if show != barsShown { barsShown = show; web?.evaluateJavaScript("__tellScrollBars(\(show))") { _, _ in } }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { barsShown = nil; apply() }   // a new page starts with its scroll bars

    @objc func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            (w.title, w.styleMask, w.isReleasedWhenClosed) = ("Tell Settings", [.titled, .closable], false)
            w.center()
            settings = w
        }
        settings?.makeKeyAndOrderFront(nil)
    }

    // Also in the Dock icon's menu
    @objc func newConversation() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        web.evaluateJavaScript("(() => { const a = document.querySelector('a[href=\"/web/conversations/new\"]'); if (a) a.click(); return !!a })()") { found, _ in
            if found as? Bool != true { self.web.load(URLRequest(url: home.appendingPathComponent("new"))) }
        }
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "New Conversation", action: #selector(newConversation), keyEquivalent: "").target = self
        return m
    }

    func zoom(to size: Double) { web.pageZoom = min(3, max(0.5, size)); defaults.set(web.pageZoom, forKey: "zoom") }
    @objc func zoomIn() { zoom(to: web.pageZoom + 0.1) }
    @objc func zoomOut() { zoom(to: web.pageZoom - 0.1) }
    @objc func actualSize() { zoom(to: 1) }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func menu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, _ key: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.keyEquivalentModifierMask = mods; return i
        }
        let menus: [(String, [NSMenuItem])] = [
            ("Tell", [item("Settings…", #selector(showSettings), ","), .separator(), item("Hide Tell", #selector(NSApplication.hide(_:)), "h"), .separator(),
                      item("Quit Tell", #selector(NSApplication.terminate(_:)), "q")]),
            ("File", [item("New Conversation", #selector(newConversation), "n")]),
            // Without an Edit menu, copy and paste shortcuts do nothing in the page
            ("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                      item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")]),
            ("View", [item("Reload", #selector(WKWebView.reload(_:)), "r"), .separator(), item("Zoom In", #selector(zoomIn), "="),
                      item("Zoom Out", #selector(zoomOut), "-"), item("Actual Size", #selector(actualSize), "0")]),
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
        c.sound = notificationSound()
        c.categoryIdentifier = "message"   // has a Reply button
        if let code = loginCode(in: c.body) {
            (c.categoryIdentifier, c.userInfo) = ("code", ["code": code])   // has a Copy Code button too
            if defaults.bool(forKey: "autoCopy") { copy(code); c.subtitle = "Copied \(code)" }
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
        if !NSApp.isActive {
            unread += 1
            if defaults.bool(forKey: "bounce") { NSApp.requestUserAttention(.informationalRequest) }
        }
    }

    // A reply typed on the banner. When the page can't be sure of the chat or can't send, nothing is sent and the window says so.
    func reply(_ text: String, to id: String, title: String) {
        web.callAsyncJavaScript("return await __tellReply(id, title, text)", arguments: ["id": id, "title": title, "text": text], in: nil, in: .page) { result in
            let how = (try? result.get()) as? String
            if how == "sent" { return }
            if how != "typed" { self.copy(text) }
            self.window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Your reply to \(title) was not sent"
            alert.informativeText = how == "typed" ? "It is typed in the chat that is open. Check it is the right chat, then press Return."
                                                   : "It is on the clipboard: open the chat and paste it."
            alert.beginSheetModal(for: self.window)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound, .list])
    }

    // A click on a banner opens the saved file, or shows the window and lets the page jump to that chat
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let request = response.notification.request, id = request.identifier
        let typed = (response as? UNTextInputNotificationResponse)?.userText ?? ""
        DispatchQueue.main.async {
            if response.actionIdentifier == "copy" {
                if let code = request.content.userInfo["code"] as? String { self.copy(code) }
            } else if response.actionIdentifier == "reply" {
                if !typed.isEmpty { self.reply(typed, to: id, title: request.content.title) }
            } else if id.hasPrefix("/") {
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
        let url = freeName(suggestedFilename, in: downloadsFolder())
        saving[download] = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = saving.removeValue(forKey: download) else { return }
        let c = UNMutableNotificationContent()
        c.title = "Saved to \(url.deletingLastPathComponent().lastPathComponent)"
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

        // A reply from a banner: sent when the open chat is the sender's, only typed when it is somebody else's
        w.loadHTMLString("""
            <a href="/web/conversations/7">Ann: see you at 5</a><textarea></textarea>
            <button aria-label="Send message" onclick="const b = document.querySelector('textarea'); document.title = 'sent:' + b.value; b.value = ''"></button>
            """, baseURL: home.appendingPathComponent("7"))
        func run(_ js: String, _ args: [String: Any] = [:]) -> String? {
            var out: String?, done = false
            w.callAsyncJavaScript(js, arguments: args, in: nil, in: .page) { out = (try? $0.get()).map { "\($0)" }; done = true }
            wait(js) { done }
            return out
        }
        wait("reply page") { run("return document.querySelector('textarea') ? 'y' : 'n'") == "y" }
        precondition(run("return await __tellReply('x', title, 'on my way', 400)", ["title": "Bob"]) == "typed" && w.title != "sent:on my way", "no reply into another chat")
        precondition(run("return await __tellReply('x', title, 'on my way', 400)", ["title": ""]) == "typed", "no reply without a name")
        precondition(run("return await __tellReply('x', title, 'on my way', 400)", ["title": "Ann"]) == "sent" && w.title == "sent:on my way", "reply sent to the sender")
        precondition(run("__tellScrollBars(false); __tellScrollBars(false); return document.adoptedStyleSheets.length") == "1", "scroll bars hidden once")
        precondition(run("__tellScrollBars(true); return document.adoptedStyleSheets.length") == "0", "scroll bars back")
        print("selftest ok")
    }
}

defaults.register(defaults: ["sound": "Default", "autoCopy": true, "badge": true, "zoom": 1.0])
let delegate = App()
if CommandLine.arguments.contains("--selftest") { delegate.selftest(); exit(0) }
// --settings-shot <png>: a picture of the settings, without opening Messages (testing)
if let i = CommandLine.arguments.firstIndex(of: "--settings-shot"), i + 1 < CommandLine.arguments.count {
    let view = NSHostingView(rootView: SettingsView())
    view.frame.size = view.fittingSize
    let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date() + 0.5)
    let shot = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: shot)
    try! shot.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()

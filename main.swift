import Cocoa
import WebKit

let remoteURL = URL(string: "https://m4k0y.github.io/devhub/")!
let localCopy = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/DevHub.html")

class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var triedLocal = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Dev Hub"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = web
        window.setFrameAutosaveName("DevHubMain")
        if !window.setFrameUsingName("DevHubMain") { window.center() }
        window.makeKeyAndOrderFront(nil)
        buildMenu()
        web.load(URLRequest(url: remoteURL, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 12))
        NSApp.activate(ignoringOtherApps: true)
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu(); appItem.submenu = app
        app.addItem(withTitle: "Acerca de Dev Hub", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Ocultar Dev Hub", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Salir de Dev Hub", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let view = NSMenu(title: "Ver"); viewItem.submenu = view
        view.addItem(withTitle: "Recargar", action: #selector(reload), keyEquivalent: "r").target = self
        view.addItem(withTitle: "Abrir copia local", action: #selector(openLocal), keyEquivalent: "l").target = self
        view.addItem(withTitle: "Pantalla completa", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Ventana"); winItem.submenu = win
        win.addItem(withTitle: "Minimizar", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
        NSApp.windowsMenu = win
    }

    @objc func reload() { triedLocal = false; web.load(URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)) }
    @objc func openLocal() { loadLocal() }

    func loadLocal() {
        guard FileManager.default.fileExists(atPath: localCopy.path) else { return }
        web.loadFileURL(localCopy, allowingReadAccessTo: localCopy.deletingLastPathComponent())
    }

    // Sin conexión: usa la copia local del escritorio
    func webView(_ w: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
        if !triedLocal { triedLocal = true; loadLocal() }
    }

    // Enlaces externos y target=_blank se abren en el navegador
    func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }
        let isMain = action.targetFrame?.isMainFrame ?? true
        if isMain && action.navigationType == .linkActivated {
            if url.scheme == "file" || url.host == remoteURL.host { decisionHandler(.allow); return }
            NSWorkspace.shared.open(url); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url { NSWorkspace.shared.open(u) }
        return nil
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

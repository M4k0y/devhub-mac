import Cocoa
import WebKit

let remoteURL = URL(string: "https://m4k0y.github.io/devhub/")!
let localCopy = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/DevHub.html")

class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var web: WKWebView!
    var triedLocal = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.userContentController.add(self, name: "cola")
        cfg.userContentController.add(self, name: "dl")
        cfg.userContentController.add(self, name: "inst")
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
        startAria()
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in self.poll() }
        Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in self.pushInv() }
    }

    func applicationWillTerminate(_ n: Notification) { ariaProc?.terminate() }

    // ---- Gestor de descargas (aria2 propio, solo 127.0.0.1, con secreto aleatorio) ----
    let aria = "/opt/homebrew/bin/aria2c"
    let rpcPort = 6810
    let secret = UUID().uuidString
    var ariaProc: Process?
    var dlDir: URL {
        let ext = URL(fileURLWithPath: "/Volumes/EXT/Descargas/DevHub")
        if FileManager.default.fileExists(atPath: "/Volumes/EXT/Descargas") { return ext }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/DevHub")
    }

    func startAria() {
        guard FileManager.default.isExecutableFile(atPath: aria) else { return }
        try? FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: aria)
        p.arguments = ["--enable-rpc", "--rpc-listen-port=\(rpcPort)", "--rpc-secret=\(secret)", "--dir=\(dlDir.path)", "-c",
                       "--max-concurrent-downloads=3", "--seed-time=0", "--file-allocation=none", "--console-log-level=error",
                       "--summary-interval=0", "--max-connection-per-server=8", "--split=8"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        ariaProc = p
    }

    func rpc(_ method: String, _ params: [Any], _ done: @escaping (Any?) -> Void) {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(rpcPort)/jsonrpc")!, timeoutInterval: 3)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["jsonrpc": "2.0", "id": "d", "method": "aria2.\(method)", "params": ["token:\(secret)"] + params]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { d, _, _ in
            let j = d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            DispatchQueue.main.async { done(j?["result"]) }
        }.resume()
    }

    func poll() {
        let keys = ["gid", "status", "totalLength", "completedLength", "downloadSpeed", "uploadSpeed", "files", "bittorrent", "errorMessage", "numSeeders"]
        var all: [[String: Any]] = []
        rpc("tellActive", [keys]) { a in
            all += (a as? [[String: Any]]) ?? []
            self.rpc("tellWaiting", [0, 50, keys]) { w in
                all += (w as? [[String: Any]]) ?? []
                self.rpc("tellStopped", [0, 30, keys]) { st in
                    all += (st as? [[String: Any]]) ?? []
                    let out: [[String: Any]] = all.map { t in
                        let files = t["files"] as? [[String: Any]]
                        let path = (files?.first?["path"] as? String) ?? ""
                        var name = (path as NSString).lastPathComponent
                        if let bt = t["bittorrent"] as? [String: Any], let info = bt["info"] as? [String: Any], let n = info["name"] as? String { name = n }
                        if name.isEmpty, let uris = files?.first?["uris"] as? [[String: Any]], let u = uris.first?["uri"] as? String { name = u }
                        return ["gid": t["gid"] ?? "", "status": t["status"] ?? "", "total": t["totalLength"] ?? "0", "done": t["completedLength"] ?? "0",
                                "speed": t["downloadSpeed"] ?? "0", "name": name, "err": t["errorMessage"] ?? "", "bt": t["bittorrent"] != nil]
                    }
                    if let d = try? JSONSerialization.data(withJSONObject: ["ok": FileManager.default.isExecutableFile(atPath: self.aria), "items": out]),
                       let s = String(data: d, encoding: .utf8) {
                        self.web.evaluateJavaScript("window.dlUpdate&&window.dlUpdate(\(s))", completionHandler: nil)
                    }
                }
            }
        }
    }

    func dlAction(_ b: [String: Any]) {
        guard let a = b["a"] as? String else { return }
        let g = (b["g"] as? String) ?? ""
        switch a {
        case "add":
            guard let u = (b["u"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  ["http://", "https://", "ftp://", "magnet:?"].contains(where: { u.lowercased().hasPrefix($0) }), u.count < 4000 else { return }
            rpc("addUri", [[u]]) { _ in }
        case "pause": rpc("pause", [g]) { _ in }
        case "resume": rpc("unpause", [g]) { _ in }
        case "remove":
            rpc("remove", [g]) { _ in self.rpc("removeDownloadResult", [g]) { _ in } }
            rpc("removeDownloadResult", [g]) { _ in }
        case "folder": NSWorkspace.shared.open(dlDir)
        case "open":
            rpc("tellStatus", [g, ["files"]]) { r in
                if let f = ((r as? [String: Any])?["files"] as? [[String: Any]])?.first?["path"] as? String,
                   URL(fileURLWithPath: f).standardized.path.hasPrefix(self.dlDir.path) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f)])
                }
            }
        default: break
        }
    }

    var invStamp: Date?
    func pushInv() {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".devhub/inventario.json")
        guard let a = try? FileManager.default.attributesOfItem(atPath: f.path), let m = a[.modificationDate] as? Date, m != invStamp,
              let d = try? Data(contentsOf: f), let s = String(data: d, encoding: .utf8) else { return }
        invStamp = m
        web.evaluateJavaScript("window.invUpdate&&window.invUpdate(\(s))", completionHandler: nil)
    }
    func markInstalled(_ name: String) {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".devhub/instalado.json")
        var arr = ((try? Data(contentsOf: f)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String]) ?? []
        if !arr.contains(name) { arr.append(name) }
        if let d = try? JSONSerialization.data(withJSONObject: arr) { try? d.write(to: f) }
    }

    func addToQueue(_ item: [String: Any]) {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".devhub")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("cola.json")
        var arr = ((try? Data(contentsOf: f)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
        if !arr.contains(where: { ($0["id"] as? String) == (item["id"] as? String) }) { arr.append(item) }
        if let d = try? JSONSerialization.data(withJSONObject: arr) { try? d.write(to: f) }
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "devhub" {
            let q = Dictionary(uniqueKeysWithValues: (URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []).compactMap { i in i.value.map { (i.name, $0) } })
            switch u.host ?? "" {
            case "install": instAction(["k": q["k"] ?? "", "n": q["n"] ?? ""])
            case "like":
                guard let n = q["n"], n.range(of: "^[A-Za-z0-9_.-]{1,60}/[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil else { break }
                addToQueue(["id": "muro:" + n, "tipo": q["t"] == "idea" ? "idea" : "me gusta", "titulo": n, "texto": String((q["d"] ?? "").prefix(300)), "url": "https://github.com/" + n, "origen": "Extensión", "estado": "nueva"])
            default: break
            }
        }
    }

    // ---- Instalar (solo comandos de una lista cerrada, con confirmación del usuario) ----
    func instAction(_ b: [String: Any]) {
        guard let kind = b["k"] as? String, let name = b["n"] as? String else { return }
        let ok = name.range(of: "^[A-Za-z0-9_.-]{1,60}(/[A-Za-z0-9_.-]{1,80})?$", options: .regularExpression) != nil
        guard ok else { return }
        var cmd: [String]
        switch kind {
        case "skills": cmd = ["npx", "--yes", "skills", "add", name, "-g", "-y"]
        case "brew":
            guard ["act","yt-dlp","jq","ripgrep","fzf","bat","tree","htop","node","python@3.12","gh","aria2","ffmpeg","lazygit","wget","git"].contains(name) else { return }
            cmd = ["brew", "install", name]
        case "cask":
            guard ["visual-studio-code","raycast","rectangle","iterm2","vlc","handbrake","obs","github","notion","figma","discord","spotify","the-unarchiver","appcleaner"].contains(name) else { return }
            cmd = ["brew", "install", "--cask", name]
        case "clone":
            guard name.contains("/") else { return }
            let base = FileManager.default.fileExists(atPath: "/Volumes/EXT/Sistema/Developer") ? "/Volumes/EXT/Sistema/Developer/DevHub-Repos" : NSHomeDirectory() + "/DevHub-Repos"
            let dest = base + "/" + name.replacingOccurrences(of: "/", with: "__")
            try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
            cmd = ["git", "clone", "--depth", "1", "https://github.com/" + name + ".git", dest]
        default: return
        }
        let alert = NSAlert()
        alert.messageText = "¿Instalar \(name)?"
        alert.informativeText = "Se ejecutará: \(cmd.joined(separator: " "))\n\nEs código de terceros. Revisa el repositorio antes (autor, última actualización y permisos)."
        alert.addButton(withTitle: "Instalar")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", cmd.map { "'\($0)'" }.joined(separator: " ")]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (env["PATH"] ?? "")
        p.environment = env
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        final class Box { var s = "" }
        let box = Box()
        func send(_ o: [String: Any]) {
            if let j = try? JSONSerialization.data(withJSONObject: o), let t = String(data: j, encoding: .utf8) {
                DispatchQueue.main.async { self.web.evaluateJavaScript("window.instProgress&&window.instProgress(\(t))", completionHandler: nil) }
            }
        }
        send(["n": name, "k": kind, "st": "start", "cmd": cmd.joined(separator: " ")])
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty, let t = String(data: d, encoding: .utf8) else { return }
            box.s += t
            if box.s.count > 4000 { box.s = String(box.s.suffix(2000)) }
            let line = t.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).last.map(String.init) ?? ""
            var pct = -1
            if let r = line.range(of: "[0-9]{1,3}%", options: .regularExpression) { pct = Int(line[r].dropLast()) ?? -1 }
            send(["n": name, "st": "run", "line": String(line.prefix(140)), "pct": pct])
        }
        p.terminationHandler = { pr in
            pipe.fileHandleForReading.readabilityHandler = nil
            let tail = String(box.s.suffix(300))
            if pr.terminationStatus == 0 { DispatchQueue.main.async { self.markInstalled(name) } }
            send(["n": name, "st": "end", "ok": pr.terminationStatus == 0, "tail": tail])
            let payload: [String: Any] = ["n": name, "ok": pr.terminationStatus == 0, "tail": tail]
            if let j = try? JSONSerialization.data(withJSONObject: payload), let s = String(data: j, encoding: .utf8) {
                DispatchQueue.main.async { self.web.evaluateJavaScript("window.instDone&&window.instDone(\(s))", completionHandler: nil) }
            }
        }
        try? p.run()
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        if m.name == "inst" { if let b = m.body as? [String: Any] { instAction(b) }; return }
        if m.name == "dl" { if let b = m.body as? [String: Any] { dlAction(b) }; return }
        guard m.name == "cola", let s = m.body as? String, s.utf8.count < 2_000_000 else { return }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".devhub")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("cola.json")
        var merged = ((try? Data(contentsOf: f)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
        let incoming = (s.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
        let have = Set(merged.compactMap { $0["id"] as? String })
        merged += incoming.filter { !have.contains(($0["id"] as? String) ?? "") }
        if let d = try? JSONSerialization.data(withJSONObject: merged) { try? d.write(to: f) }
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

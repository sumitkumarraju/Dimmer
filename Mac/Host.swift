import SwiftUI
import Combine
import Network
import ServiceManagement
import CoreImage.CIFilterBuiltins

final class HostModel: ObservableObject {
    @Published var pair: Pairing?
    @Published var status = "Starting…"
    @Published var online = 0
    @Published var lastConnected: Date? = UserDefaults.standard.object(forKey:"lastLiveSession") as? Date
    @Published var benq: String?
    func refreshScreens() {
        benq = NSScreen.screens.first { $0.localizedName.uppercased().contains("EW270Q") }?.localizedName
    }
    @Published var note = ""
    let web = WebHost()
    let sharing = ScreenShare()
    private let desk = Desk()
    private var server: NWListener?
    private var clients: [UUID:Channel] = [:]
    private var lastSeen: [UUID:Date] = [:]
    private var timer: Timer?
    init() {
        web.change = { [weak self] change in
            guard let self else {return}
            self.online += change
            if change > 0 {self.lastConnected = Date()}
        }
        web.gone = { [weak self] id in self?.sharing.disconnected(id) }
        web.desktop = { [weak self] r,id,reply in self?.sharing.handle(r,from:id,reply:reply) }
        web.status = { [weak self] r,reply in self?.desk.run(r,completion:reply) }
        start(false)
        timer = Timer.scheduledTimer(withTimeInterval:5,repeats:true) { [weak self] _ in
            guard let self else { return }
            for (id,time) in self.lastSeen where Date().timeIntervalSince(time) > 16 { self.clients[id]?.close() }
        }
    }
    func start(_ reset:Bool) {
        do {
            let folder = URL.applicationSupportDirectory.appending(path:"Dimmer",directoryHint:.isDirectory)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let path = folder.appending(path:"pairing")
            let p: Pairing
            if !reset, let text = try? String(contentsOf:path,encoding:.utf8), let saved = Pairing(text) { p = saved }
            else {
                p = Pairing((0..<16).map { _ in String(format:"%02x",UInt8.random(in:0...255)) }.joined())!
                try Data(p.key.utf8).write(to:path,options:.atomic)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
            }
            if reset { sharing.stop() }
            server?.cancel()
            for session in Array(clients.values) { session.close() }
            pair = p
            web.configure(p,reset:reset)
            let listener = try NWListener(using:p.parameters())
            server = listener
            listener.service = .init(name:p.name,type:Pairing.type)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, self.server === listener else { return }
                switch state {
                case .ready: self.status = "Ready to pair"
                case .waiting, .failed: self.status = "Check Local Network access"
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] c in
                guard let self, self.server === listener, self.clients.count < 8 else { c.cancel(); return }
                let id = UUID()
                let client = Channel(c)
                self.clients[id] = client
                self.lastSeen[id] = Date()
                var authenticated = false
                client.ready = { [weak self] in
                    authenticated = true
                    self?.online += 1
                    let now = Date()
                    self?.lastConnected = now
                    UserDefaults.standard.set(now, forKey:"lastLiveSession")
                    self?.receive(id)
                }
                client.ended = { [weak self] in
                    self?.sharing.disconnected(id)
                    if authenticated { self?.online -= 1 }
                    self?.clients[id] = nil
                    self?.lastSeen[id] = nil
                }
                client.start()
            }
            listener.start(queue:.main)
        } catch { status = "Can’t start Dimmer"; note = error.localizedDescription }
    }
    private func receive(_ id:UUID) {
        clients[id]?.read { [weak self] (r:Request) in
            guard let self, self.clients[id] != nil else { return }
            self.lastSeen[id] = Date()
            if r.action == .desktop {
                self.sharing.handle(r, from:id) { [weak self] packet in
                    self?.clients[id]?.send(packet) {}
                }
                self.receive(id)
                return
            }
            self.desk.run(r) { [weak self] reply in
                self?.clients[id]?.send(reply) { [weak self] in self?.receive(id) }
            }
        }
    }
    func restore() {
        note = "Restoring…"
        desk.run(Request(action:.restore)) { [weak self] r in self?.note = r.error ?? "Displays restored" }
    }
}

struct ConnectView: View {
    @ObservedObject var model: HostModel
    @ObservedObject var web: WebHost
    init(model:HostModel) { self.model = model; self.web = model.web }
    @State private var reveal = false
    @State private var confirm = false
    @State private var login = SMAppService.mainApp.status == .enabled
    func qr(_ key:String,webLink:Bool = false) -> NSImage {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data((webLink ? key:"dimmer1:"+key).utf8)
        f.correctionLevel = "M"
        let image = f.outputImage!.transformed(by:CGAffineTransform(scaleX:9,y:9))
        return NSImage(cgImage:CIContext().createCGImage(image,from:image.extent)!,size:.zero)
    }
    var body: some View {
        VStack(spacing:16) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:54,height:54)
                VStack(alignment:.leading,spacing:3) {
                    Text("Dimmer").font(.title.bold())
                    Label(model.online > 0 ? "iPhone · Connected" : (model.status == "Ready to pair" ? "iPhone · Disconnected" : model.status),systemImage:"circle.fill")
                        .font(.caption).foregroundStyle(model.online > 0 ? .green : .secondary)
                    Label(model.benq == nil ? "BenQ · Disconnected" : "BenQ · Connected",systemImage:"display")
                        .font(.caption).foregroundStyle(model.benq == nil ? Color.secondary : Color.green)
                }
                Spacer()
                Toggle("Open at login",isOn:$login).toggleStyle(.switch).controlSize(.small)
                    .onChange(of:login) { _,on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch { model.note = error.localizedDescription; login = SMAppService.mainApp.status == .enabled }
                    }
            }
            Divider()
            if let p = model.pair {
                if web.accepting {
                    if let code = web.code {
                        Text("Check both screens").font(.title2.bold())
                        Text(code).font(.system(size:36,weight:.bold,design:.monospaced))
                        Text("Only allow if the same number appears on your phone. This replaces any previous browser and grants access to enabled controls.").fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.center)
                        Button("Allow this browser") {web.approve()}.buttonStyle(.borderedProminent)
                    } else {
                        Text("Install on iPhone").font(.title2.bold())
                        Image(nsImage:qr(web.address,webLink:true)).resizable().interpolation(.none).frame(width:150,height:150).padding(12).background(.white,in:RoundedRectangle(cornerRadius:12))
                        Text(web.address).textSelection(.enabled).font(.callout.monospaced())
                        Text("Scan on trusted Wi-Fi. In Safari, choose Share → Add to Home Screen. Open the icon and tap Pair before approving the matching number.").multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                    }
                    Button("Cancel"){web.dismiss()}
                } else if reveal {
                    Image(nsImage:qr(p.key)).resizable().interpolation(.none).frame(width:180,height:180)
                        .padding(22).background(.white,in:RoundedRectangle(cornerRadius:18))
                    Text(p.key).font(.system(.body,design:.monospaced)).textSelection(.enabled)
                    Text("Scan in Dimmer on your iPhone. Keep this code private.").font(.callout).foregroundStyle(.secondary)
                    Button("Hide pairing code") { reveal = false }
                } else {
                    Image(systemName:"iphone.radiowaves.left.and.right").font(.system(size:53)).foregroundStyle(.orange).padding(.top,12)
                    Text(model.online > 0 ? "iPhone connected" : "Connect your iPhone").font(.title2.bold())
                    Text(model.online > 0 ? (model.benq == nil ? "Your iPhone can control this Mac. Connect the BenQ to use Monitor menu." : "Open Monitor menu on your iPhone to adjust your BenQ.") : "Use Add web app for Safari. Use Show pairing code for the native Dimmer app.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth:320).fixedSize(horizontal:false,vertical:true)
                    if model.online == 0, let date = model.lastConnected {
                        Text("Last connection " + date.formatted(date:.abbreviated,time:.shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Add web app") { web.invite() }.controlSize(.large).buttonStyle(.borderedProminent)
                    HStack {
                        Button("Show pairing code") { reveal = true }
                        if web.paired {Button("Forget browser") {web.forget()} }
                        if web.active { Button("Web off") {web.stop()} }
                    }
                    if let issue = web.issue {Text(issue).foregroundStyle(.orange)}
                }
            }
            if !reveal && !web.accepting {
                Divider()
                ShareControls(share:model.sharing)
            }
            if !model.note.isEmpty { Text(model.note).font(.callout) }
            Divider()
            HStack {
                Button("Restore displays") { model.restore() }
                Spacer()
                Button("Reset pairing…") { confirm = true }
            }
        }.padding(22).frame(width:420).fixedSize(horizontal:false,vertical:true)
            .onChange(of:model.online) { _,n in if n > 0 { reveal = false } }
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.willCloseNotification)) { event in
                if (event.object as? NSWindow)?.identifier?.rawValue == "Dimmer.Pair" {
                    reveal = false
                    web.dismiss()
                }
            }
            .alert("Disconnect all paired phones?",isPresented:$confirm) {
                Button("Reset pairing", role:.destructive) { model.start(true); reveal = false }
                Button("Cancel", role:.cancel) {}
            } message: { Text("Pair again with the new code to regain access.") }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    let model = HostModel()
    var item: NSStatusItem!
    private var connectionObserver: AnyCancellable?
    private var displayObserver: AnyCancellable?
    var window:NSWindow!
    func applicationDidFinishLaunching(_ notification:Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        let phoneStatus = NSMenuItem(title:"iPhone · Disconnected",action:nil,keyEquivalent:"")
        let displayStatus = NSMenuItem(title:"BenQ · Disconnected",action:nil,keyEquivalent:"")
        menu.addItem(phoneStatus)
        menu.addItem(displayStatus)
        menu.addItem(.separator())
        model.refreshScreens()
        displayObserver = NotificationCenter.default.publisher(for:NSApplication.didChangeScreenParametersNotification)
            .receive(on:DispatchQueue.main)
            .sink { [weak self] _ in self?.model.refreshScreens() }
        let stop = menu.addItem(withTitle:"Stop screen remote",action:#selector(stopSharing),keyEquivalent:"")
        stop.target = self
        connectionObserver = model.$online.combineLatest(model.$benq,model.sharing.$enabled,model.sharing.$live)
            .receive(on:DispatchQueue.main)
            .sink { [weak self] count,benq,enabled,live in
                guard let button = self?.item.button else {return}
                let connected = count > 0
                phoneStatus.title = connected ? "iPhone · Connected" : "iPhone · Disconnected"
                displayStatus.title = benq.map { $0 + " · Connected" } ?? "BenQ EW270Q · Disconnected"
                phoneStatus.image = NSImage(systemSymbolName:"iphone",accessibilityDescription:nil)
                displayStatus.image = NSImage(systemSymbolName:"display",accessibilityDescription:nil)
                stop.isHidden = !enabled
                button.title = live ? " Sharing" : (connected ? " Connected" : "")
                button.image = NSImage(systemSymbolName:connected ? "sun.max.circle.fill" : "sun.max.circle",accessibilityDescription:"Dimmer")
                button.toolTip = phoneStatus.title + "\n" + displayStatus.title
                button.setAccessibilityLabel("Dimmer, " + phoneStatus.title + ", " + displayStatus.title)
            }
        for (name,sel) in [("Dimmer • Pair iPhone…",#selector(show)), ("Restore displays",#selector(restore)), ("Quit Dimmer",#selector(quit))] {
            let entry = menu.addItem(withTitle:name,action:sel,keyEquivalent:"")
            entry.target = self
        }
        item.menu = menu
        window = NSWindow(contentViewController:NSHostingController(rootView:ConnectView(model:model)))
        window.identifier = .init("Dimmer.Pair")
        window.title = "Dimmer"
        window.styleMask = [.titled,.closable]
        window.isReleasedWhenClosed = false
        window.center()
        if !UserDefaults.standard.bool(forKey:"opened") { show() }
    }
    @objc func stopSharing() { model.sharing.stop() }
    @objc func restore() { model.restore(); show() }
    @objc func show() {
        UserDefaults.standard.set(true,forKey:"opened")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { model.sharing.stop() }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool { show(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
}

@main struct DimmerMac: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}

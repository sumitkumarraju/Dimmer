import SwiftUI
import Security
import Network

private enum Vault {
    static let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"com.sumitkumarraju.dimmer", kSecAttrAccount as String:"mac"]
    static func read() -> Pairing? {
        var q = query
        q[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&output) == errSecSuccess, let data = output as? Data else { return nil }
        return Pairing(String(decoding:data,as:UTF8.self))
    }
    static func save(_ p:Pairing) -> Bool {
        clear()
        var q = query
        q[kSecValueData as String] = Data(p.key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary,nil) == errSecSuccess
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}

final class Remote: ObservableObject {
    @Published private(set) var pair = Vault.read()
    @Published var report: StateReport?
    @Published var status = "Looking for your Mac…"
    @Published var error: String?
    @Published var busy = false
    @Published var lastMenu:MonitorReply?
    @Published var menuProblem:String?
    @Published var completed:UUID?
    @Published var lastKeyboard = UserDefaults.standard.integer(forKey:"lastKeyboard")
    private var browser: NWBrowser?
    private var channel: Channel?
    private var pending = [Request]()
    private var timer: Timer?
    private var deadline: DispatchWorkItem?
    private var retry: DispatchWorkItem?
    private var active = false

    func save(_ text:String) {
        let key = text.hasPrefix("dimmer1:") ? String(text.dropFirst(8)):text
        guard let p = Pairing(key) else { error = "Enter the 32 characters below the QR code."; return }
        guard Vault.save(p) else { error = "Unlock your iPhone to save the key."; return }
        pair = p
        error = nil
        resume()
    }
    func forget() {
        pause()
        Vault.clear()
        pair = nil
        error = nil
    }
    func pause() {
        active = false
        retry?.cancel()
        deadline?.cancel()
        timer?.invalidate()
        browser?.cancel()
        browser = nil
        let old = channel
        channel = nil
        old?.close()
        pending = []
        report = nil
        busy = false
    }
    private func lost() {
        guard active else { return }
        pause()
        status = "Reconnecting…"
        let work = DispatchWorkItem { [weak self] in self?.resume() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline:.now()+2,execute:work)
    }
    func resume() {
        pause()
        guard let pair else { return }
        active = true
        status = "Looking for your Mac…"
        let b = NWBrowser(for:.bonjour(type:Pairing.type,domain:"local."),using:.tcp)
        browser = b
        b.stateUpdateHandler = { [weak self,weak b] state in
            guard let self, self.browser === b else { return }
            switch state {
            case .waiting: self.status = "Check Local Network access"
            case .failed: self.lost()
            default: break
            }
        }
        b.browseResultsChangedHandler = { [weak self,weak b] entries,_ in
            guard let self, self.browser === b, self.active, self.channel == nil else { return }
            for e in entries {
                guard case let .service(name,_,_,_) = e.endpoint, name == pair.name else { continue }
                self.status = "Connecting…"
                let c = Channel(NWConnection(to:e.endpoint,using:pair.parameters()))
                self.channel = c
                c.ended = { [weak self,weak c] in
                    if let self, let c, self.channel === c { self.lost() }
                }
                c.ready = { [weak self] in
                    guard let self else { return }
                    self.browser?.cancel()
                    self.browser = nil
                    self.perform(.init(action:.status))
                    self.timer = .scheduledTimer(withTimeInterval:3,repeats:true) { [weak self] _ in
                        guard let self, !self.busy else { return }
                        self.perform(.init(action:.status))
                    }
                }
                self.timeout()
                c.start()
                break
            }
        }
        b.start(queue:.main)
    }
    private func timeout() {
        deadline?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lost() }
        deadline = work
        DispatchQueue.main.asyncAfter(deadline:.now()+12,execute:work)
    }
    func perform(_ r:Request) {
        guard let c = channel else { return }
        if busy {
            if r.action == .brightness || r.action == .keyboard {
                pending.removeAll { $0.id == r.id && $0.action == r.action }
            }
            if pending.count < 8 { pending.append(r) }
            return
        }
        busy = true
        timeout()
        c.send(r) { [weak self,weak c] in
            c?.read { [weak self] (value:StateReport) in
                guard let self, self.channel === c else { return }
                self.deadline?.cancel()
                self.busy = false
                self.status = "Connected"
                if let n = value.keyboard, n > 0, n != self.lastKeyboard {
                    self.lastKeyboard = n
                    UserDefaults.standard.set(n,forKey:"lastKeyboard")
                }
                self.report = value
                if let issued = r.issued {
                    self.lastMenu = value.menu
                    self.menuProblem = value.error
                    self.completed = issued
                } else if let issue = value.error { self.error = issue }
                if !self.pending.isEmpty { self.perform(self.pending.removeFirst()) }
            }
        }
    }
}

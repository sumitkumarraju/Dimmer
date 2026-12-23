import Foundation
import Combine
import Network
import CryptoKit
import SystemConfiguration

private final class BrowserPeer {
    let connection:NWConnection
    let id = UUID()
    let salt = Data((0..<32).map{_ in UInt8.random(in:0...255)})
    var seen = Date()
    var key:SymmetricKey?
    var publicID = ""
    var ready = false
    var confirmed = false
    var busy = false
    var rx:UInt64 = 0
    var tx:UInt64 = 0
    init(_ c:NWConnection) {connection=c}
    private func counter(_ n:UInt64,server:Bool) -> Data {
        var bytes = Data([server ? 1:0,0,0,0])
        withUnsafeBytes(of:n.bigEndian) { bytes.append(contentsOf:$0) }
        return bytes
    }
    func read(_ data:Data) throws ->Data {
        guard let key else {throw CocoaError(.fileReadCorruptFile)}
        let packet = try ChaChaPoly.SealedBox(combined:counter(rx,server:false)+data)
        let clear = try ChaChaPoly.open(packet,using:key)
        rx += 1
        return clear
    }
    func send<T:Encodable>(_ item:T) {
        guard let json = try? JSONEncoder().encode(item) else {return}
        write(json)
    }
    func write(_ data:Data) {
        var bytes = data
        if let key {
            guard let nonce = try? ChaChaPoly.Nonce(data:counter(tx,server:true)),
                  let sealed = try? ChaChaPoly.seal(data,using:key,nonce:nonce) else {connection.cancel();return}
            bytes = sealed.ciphertext + sealed.tag
            tx += 1
        }
        let meta = NWProtocolWebSocket.Metadata(opcode:.binary)
        let context = NWConnection.ContentContext(identifier:"remote",metadata:[meta])
        connection.send(content:bytes,contentContext:context,isComplete:true,completion:.contentProcessed { [weak self] e in
            if e != nil { self?.connection.cancel() }
        })
    }
}

final class WebHost:ObservableObject {
    @Published var code:String?
    @Published var accepting = false
    @Published var issue:String?
    @Published var paired = UserDefaults.standard.string(forKey:"webTrustedID") != nil
    @Published var active = UserDefaults.standard.bool(forKey:"browserEnabled")
    private var pending:UUID?
    private var expires = Date.distantPast
    private var http:NWListener?
    private var ws:NWListener?
    private var peers = [UUID:BrowserPeer]()
    private var identity:Curve25519.KeyAgreement.PrivateKey?
    private var timer:Timer?

    var change:((Int)->Void)?
    var gone:((UUID)->Void)?
    var desktop:((Request,UUID,@escaping(DesktopPacket)->Void)->Void)?
    var status:((Request,@escaping(StateReport)->Void)->Void)?
    // Prefer the current LAN address even when multicast DNS is blocked.
    var address:String {
        var list:UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0, let head = list {
            defer {freeifaddrs(head)}
            var ptr:UnsafeMutablePointer<ifaddrs>? = head
            while let node = ptr {
                let item = node.pointee
                ptr = item.ifa_next
                guard let addr = item.ifa_addr, addr.pointee.sa_family == AF_INET,
                      String(cString:item.ifa_name).hasPrefix("en"),
                      item.ifa_flags & UInt32(IFF_UP) != 0 else {continue}
                var host = [CChar](repeating:0,count:Int(NI_MAXHOST))
                if getnameinfo(addr,socklen_t(addr.pointee.sa_len),&host,socklen_t(host.count),nil,0,NI_NUMERICHOST)==0 {
                    let ip = String(cString:host)
                    if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || (ip.hasPrefix("172.") && (16...31).contains(Int(ip.split(separator:".")[1]) ?? 0)) {
                        return "http://" + ip + ":57890/"
                    }
                }
            }
        }
        return hostnameURL
    }
    var hostnameURL:String {
        let name = (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "localhost"
        return "http://" + name + ".local:57890/"
    }
    func configure(_ key:Pairing,reset:Bool) {
        if reset {forget();stop()}
        identity = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation:Data(SHA256.hash(data:Data(("Dimmer web v1 "+key.key).utf8))))
        if active {start()}
    }
    func invite() {
        start()
        expires = Date().addingTimeInterval(300)
        accepting = active
    }
    func dismiss() {
        accepting = false
        if let id = pending { peers[id]?.connection.cancel() }
        pending = nil
        code = nil
    }
    func forget() {
        dismiss()
        UserDefaults.standard.removeObject(forKey:"webTrustedID")
        paired = false
        for p in Array(peers.values) {p.connection.cancel(); remove(p)}
    }
    func stop() {
        dismiss()
        active = false
        UserDefaults.standard.set(false,forKey:"browserEnabled")
        http?.cancel(); http = nil
        ws?.cancel(); ws = nil
        timer?.invalidate()
        for p in Array(peers.values) {p.connection.cancel(); remove(p)}
    }
    private func start() {
        guard http == nil, identity != nil else {return}
        do {
            issue = nil
            let a = NWParameters.tcp
            a.acceptLocalOnly = true
            a.allowLocalEndpointReuse = true
            let http = try NWListener(using:a,on:57890)
            self.http = http
            http.newConnectionHandler = { [weak self] c in self?.serve(c) }
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            let params = NWParameters(tls:nil,tcp:tcp)
            params.acceptLocalOnly = true
            params.allowLocalEndpointReuse = true
            let options = NWProtocolWebSocket.Options()
            options.autoReplyPing = true
            options.maximumMessageSize = 16384
            options.setClientRequestHandler(.main) { [weak self] protocols,headers in
                let origin = headers.first(where:{$0.name.lowercased() == "origin"})?.value.lowercased()
                let allowed = origin != nil && (origin == self?.address.lowercased().dropLast().description || origin == self?.hostnameURL.lowercased().dropLast().description || origin == "http://localhost:57890" || origin == "http://127.0.0.1:57890")
                return NWProtocolWebSocket.Response(status:allowed ? .accept:.reject,subprotocol:nil)
            }
            params.defaultProtocolStack.applicationProtocols.insert(options,at:0)
            let ws = try NWListener(using:params,on:57891)
            self.ws = ws
            ws.newConnectionHandler = { [weak self] c in self?.open(c) }
            for listener in [http,ws] {
                listener.stateUpdateHandler = { [weak self] state in
                    if case .failed(let error) = state { self?.issue = error.localizedDescription; self?.stop() }
                }
                listener.start(queue:.main)
            }
            active = true
            UserDefaults.standard.set(true,forKey:"browserEnabled")
            timer = Timer.scheduledTimer(withTimeInterval:3,repeats:true) { [weak self] _ in
                guard let self else {return}
                if self.accepting && Date() > self.expires {self.dismiss()}
                for p in self.peers.values where Date().timeIntervalSince(p.seen) > 16 { p.connection.cancel() }
            }
        } catch {issue = error.localizedDescription; stop()}
    }

    private func serve(_ c:NWConnection) {
        c.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+8) { c.cancel() }
        func read(_ start:Data) {
            c.receive(minimumIncompleteLength:1,maximumLength:8192) { chunk,_,_,error in
                guard let chunk, !chunk.isEmpty, error == nil, start.count+chunk.count < 16384 else {c.cancel();return}
                let input = start + chunk
                guard let text = String(data:input,encoding:.utf8), text.contains("\r\n\r\n") else {read(input);return}
                let columns = text.prefix(while:{$0 != "\r\n"}).split(separator:" ")
                guard columns.count > 1,columns[0] == "GET" else {c.cancel();return}
                let path = String(columns[1].prefix(while:{$0 != "?"}))
                let files = ["/":"text/html; charset=utf-8","/app.js":"application/javascript","/style.css":"text/css","/icon.png":"image/png","/manifest.webmanifest":"application/manifest+json","/sw.js":"application/javascript","/menu.json":"application/json"]
                let mime = files[path]
                let url = Bundle.main.resourceURL?.appendingPathComponent("Site").appendingPathComponent(path == "/" ? "index.html":String(path.dropFirst()))
                let data = mime != nil ? url.flatMap { try? Data(contentsOf:$0) } : nil
                let bytes = data ?? Data()
                let status = data == nil ? "404 Not Found":"200 OK"
                let header = "HTTP/1.1 \(status)\r\nContent-Type: \(mime ?? "text/plain")\r\nContent-Length: \(bytes.count)\r\nCache-Control: no-cache\r\nX-Frame-Options: DENY\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'self'; frame-ancestors 'none'; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; connect-src 'self' ws: wss:; object-src 'none'; base-uri 'none'\r\nConnection: close\r\n\r\n"
                c.send(content:Data(header.utf8)+bytes,completion:.contentProcessed { _ in c.cancel() })
            }
        }
        read(Data())
    }
    private func open(_ c:NWConnection) {
        guard active, peers.count < 8, let identity else {c.cancel();return}
        let p = BrowserPeer(c)
        peers[p.id] = p
        c.stateUpdateHandler = { [weak self,weak p] state in
            guard let self, let p else {return}
            switch state {
            case .ready: p.write(identity.publicKey.rawRepresentation+p.salt); self.receive(p)
            case .failed,.cancelled: self.remove(p)
            default: break
            }
        }
        c.start(queue:.main)
    }
    private func remove(_ p:BrowserPeer) {
        guard peers.removeValue(forKey:p.id) != nil else {return}
        if pending == p.id {pending = nil;code = nil}
        if p.ready {change?(-1);gone?(p.id)}
    }
    private func receive(_ p:BrowserPeer) {
        p.connection.receiveMessage { [weak self,weak p] data,context,_,error in
            guard let self,let p, self.peers[p.id] != nil else {return}
            guard let data,error == nil, data.count <= 16384,
                  (context?.protocolMetadata(definition:NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode == .binary else {p.connection.cancel();return}
            do {
                if p.key == nil, let identity = self.identity {
                    guard data.count == 64 else {p.connection.cancel();return}
                    let client = try Curve25519.KeyAgreement.PublicKey(rawRepresentation:Data(data.prefix(32)))
                    p.publicID = client.rawRepresentation.base64EncodedString()
                    let secret = try identity.sharedSecretFromKeyAgreement(with:client)
                    p.key = secret.hkdfDerivedSymmetricKey(using:SHA256.self,salt:p.salt+data.suffix(32),sharedInfo:Data("Dimmer web v1".utf8),outputByteCount:32)
                    p.send(["state":"verify"])
                } else {
                    let plain = try p.read(data)
                    p.seen = Date()
                    if !p.confirmed {
                        guard plain == Data("pair".utf8) else { p.connection.cancel();return }
                        p.confirmed = true
                        if p.publicID == UserDefaults.standard.string(forKey:"webTrustedID") { self.authorize(p) }
                        else if self.accepting && self.pending == nil && Date() < self.expires, let key = p.key {
                            let auth = HMAC<SHA256>.authenticationCode(for:Data("match".utf8),using:key)
                            let number = auth.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                            self.code = String(format:"%06u",number % 1000000)
                            self.pending = p.id
                            p.send(["state":"match"])
                        } else { p.send(["state":"invite"]) }
                    } else if p.ready { try self.process(plain,peer:p) }
                }
                self.receive(p)
            } catch {p.connection.cancel()}
        }
    }
    func approve() {
        guard accepting, Date() < expires, let id = pending,let p = peers[id] else {return}
        for old in Array(peers.values) where old.ready && old.publicID != p.publicID {old.connection.cancel();remove(old)}
        UserDefaults.standard.set(p.publicID,forKey:"webTrustedID")
        paired = true
        pending = nil
        dismiss()
        authorize(p)
    }
    private func authorize(_ p:BrowserPeer) {
        p.ready = true
        change?(1)
        p.send(["state":"ready"])
    }
    private func process(_ data:Data,peer p:BrowserPeer) throws {
        if data == Data("end".utf8) { gone?(p.id); return }
        let r = try JSONDecoder().decode(Request.self,from:data)
        if r.action == .desktop {
            desktop?(r,p.id) { [weak p] packet in
                guard let p else {return}
                if let bytes = packet.image {
                    var prefix = Data([0x44,packet.control ? 1:0])
                    withUnsafeBytes(of:UInt32(truncatingIfNeeded:packet.sequence).bigEndian) {prefix.append(contentsOf:$0)}
                    withUnsafeBytes(of:(packet.display ?? 0).bigEndian) {prefix.append(contentsOf:$0)}
                    for set in packet.sets ?? [] {
                        withUnsafeBytes(of:UInt32(set.count).bigEndian) {prefix.append(contentsOf:$0)}
                        prefix.append(set)
                    }
                    p.write(prefix+bytes)
                } else {p.send(packet)}
            }
        } else if !p.busy {
            p.busy = true
            status?(r) { [weak p] report in p?.busy = false; p?.send(report) }
        }
    }
}

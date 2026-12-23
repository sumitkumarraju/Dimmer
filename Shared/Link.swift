import Foundation
import Network
import CryptoKit
import Security

struct Panel: Codable, Identifiable {
    var id: UInt32
    var name: String
    var builtIn: Bool
    var active: Bool
    var brightness: Int?
    var hz: Int
    var retina: RetinaSettings?
}

struct StateReport: Codable {
    var computer: String
    var panels: [Panel]
    var keyboard: Int?
    var lidClosed: Bool?
    var menu: MonitorReply?
    var error: String?
}

struct Request: Codable {
    enum Action: String, Codable { case status, brightness, keyboard, connect, disconnect, sleep, wake, restore, lightsOut, menu, adjust, retina, desktop }
    let action: Action
    var id: UInt32?
    var level: Int?
    var group: Int?
    var code: Int?
    var issued: UUID?
    var video: Bool?
    var inputs: [DesktopAction]?
    var sequence: UInt64?
}

struct Pairing {
    static let type = "_dimmer-ctl._tcp"
    let key: String
    var name: String {
        "Dimmer-" + SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format:"%02x",$0) }.joined()
    }
    init?(_ code: String) {
        let text = code.lowercased().filter { !$0.isWhitespace && $0 != "-" }
        guard text.utf8.count == 32, text.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        key = text
    }
    func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let opts = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(opts, .TLSv12)
        let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!
        sec_protocol_options_append_tls_ciphersuite(opts, suite)
        let secret = Array(key.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Array(name.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(opts, secret as dispatch_data_t, identity as dispatch_data_t)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 6
        tcp.noDelay = true
        let p = NWParameters(tls: tls, tcp: tcp)
        p.prohibitedInterfaceTypes = [.cellular]
        return p
    }
}

// One in-flight RPC per socket. The length bound applies before decoding.
final class Channel {
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return e
    }()
    let socket: NWConnection
    private var buffer = Data()
    var ended: (() -> Void)?
    var ready: (() -> Void)?
    private var closed = false
    private let limit: Int
    private var scanned = 0
    init(_ c: NWConnection, limit: Int = 16384) { socket = c; self.limit = limit }
    func start() {
        socket.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.ready?()
            case .waiting, .failed, .cancelled: self?.close()
            default: break
            }
        }
        socket.start(queue: .main)
    }
    func close() {
        guard !closed else { return }
        closed = true
        socket.cancel()
        ended?()
        ready = nil
        ended = nil
    }
    func send<T: Encodable>(_ message: T, then: @escaping () -> Void) {
        guard var bytes = try? Self.encoder.encode(message), !closed else { close(); return }
        bytes.append(10)
        socket.send(content: bytes, completion: .contentProcessed { [weak self] error in
            guard let self, !self.closed else { return }
            if error != nil { self.close() } else { then() }
        })
    }
    func read<T: Decodable>(_ callback: @escaping (T) -> Void) {
        guard !closed else { return }
        if let end = buffer.dropFirst(scanned).firstIndex(of: 10) {
            guard let item = try? JSONDecoder().decode(T.self, from: buffer[..<end]) else { close(); return }
            buffer.removeSubrange(...end)
            scanned = 0
            callback(item)
            return
        }
        scanned = buffer.count
        guard buffer.count < limit else { close(); return }
        socket.receive(minimumIncompleteLength: 1, maximumLength: min(65536,limit - buffer.count)) { [weak self] data, _, _, error in
            guard let self, !self.closed else { return }
            guard let data, !data.isEmpty, error == nil else { self.close(); return }
            self.buffer.append(data)
            self.read(callback)
        }
    }
}

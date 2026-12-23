import SwiftUI
import Network

final class DesktopLink: ObservableObject {
    @Published private(set) var image: VideoSurface?
    private let surface = VideoSurface()
    @Published var fps = 0
    private var samples = 0
    private var measurement = Date()
    private var timer:Timer?
    @Published private(set) var control = false
    @Published private(set) var message: String?
    private var browser: NWBrowser?
    private var channel: Channel?
    private var timeout: DispatchWorkItem?
    private var sequence: UInt64 = 0
    private var display: UInt32 = 0
    private var started = Date()

    func stop(_ reason:String? = nil) {
        timeout?.cancel()
        timer?.invalidate()
        timer = nil
        browser?.cancel()
        browser = nil
        let old = channel
        channel = nil
        old?.close()
        surface.reset()
        fps = 0
        image = nil
        control = false
        sequence = 0
        message = reason
    }

    func connect(_ pair:Pairing?, _ screen:UInt32) {
        stop()
        guard let pair else { stop("Pair with Dimmer Mac first."); return }
        display = screen
        let b = NWBrowser(for:.bonjour(type:Pairing.type,domain:"local."),using:.tcp)
        browser = b
        b.browseResultsChangedHandler = { [weak self, weak b] results,_ in
            guard let self, let b, self.browser === b, self.channel == nil else { return }
            for result in results {
                guard case let .service(name,_,_,_) = result.endpoint, name == pair.name else { continue }
                b.cancel()
                self.browser = nil
                let c = Channel(NWConnection(to:result.endpoint,using:pair.parameters()),limit:2_100_000)
                self.channel = c
                c.ended = { [weak self,weak c] in
                    if let self, let c, self.channel === c { self.stop("Connection ended. Enable screen remote on your Mac and reconnect.") }
                }
                c.ready = { [weak self,weak c] in
                    guard let self, let c, self.channel === c else { return }
                    self.started = Date()
                    self.read(c)
                    self.heartbeat()
                    self.timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in self?.heartbeat() }
                }
                c.start()
                break
            }
        }
        b.start(queue:.main)
        armTimeout()
    }

    private func armTimeout() {
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop("No response. Check Dimmer Mac and Wi-Fi.") }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline:.now()+9,execute:work)
    }
    func select(_ screen:UInt32) {
        display = screen
        surface.reset()
        fps = 0
        image = nil
        control = false
        started = Date()
        sequence = 0
        heartbeat()
    }
    func send(_ input:DesktopAction) {
        guard control, image != nil, input.valid else { return }
        channel?.send(Request(action:.desktop,id:display,video:true,inputs:[input],sequence:sequence)) {}
    }
    private func heartbeat() {
        channel?.send(Request(action:.desktop,id:display,video:true,sequence:sequence)) {}
        let elapsed = Date().timeIntervalSince(measurement)
        if elapsed >= 0.8 { fps = Int((Double(samples)/elapsed).rounded()); samples = 0; measurement = Date() }
        if image == nil && Date().timeIntervalSince(started) > 9 { stop("No picture. Check screen recording access on the Mac.") }
    }
    private func read(_ c:Channel) {
        c.read { [weak self,weak c] (packet:DesktopPacket) in
            guard let self, let c, self.channel === c else {return}
            if let message = packet.message { self.stop(message); return }
            if packet.display == nil || packet.display == self.display {
                if packet.image != nil {
                    guard self.surface.present(packet) else { self.stop("Cannot decode the Mac video. Reconnect to try again."); return }
                    if self.image == nil {self.image = self.surface}
                    self.samples += 1
                    self.sequence = packet.sequence
                    if packet.sequence % 2 == 0 {
                        c.send(Request(action:.desktop,id:self.display,video:true,inputs:[],sequence:self.sequence)) {}
                    }
                }
                if self.control != packet.control {self.control = packet.control}
                if packet.image == nil { self.armTimeout() }
            }
            self.read(c)
        }
    }
}

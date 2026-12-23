// A local synthetic screen for UI/transport tests, independent of the real Mac.
// Run with a temporary, unique 32-hex test key file also given to the paired simulator.
import AppKit
import CoreMedia
import CoreVideo
import Network

@main class Fixture {
    static var server:NWListener!
    static var clients = [UUID:Channel]()
    static var encoder:Frames?
    static var timer:DispatchSourceTimer?
    static var tick:UInt64 = 0
    static var passed = false
    static var received = Set<String>()
    static let expected:Set<String> = ["click","twice","right","move","down","drag","up","scroll","text","key"]
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let key = Pairing(try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8)) else {exit(1)}
        server = try NWListener(using:key.parameters())
        server.service = .init(name:key.name,type:Pairing.type)
        server.newConnectionHandler = { c in
            let id = UUID(), peer = Channel(c)
            clients[id] = peer
            peer.ended = { clients[id] = nil }
            peer.ready = { receive(id) }
            peer.start()
        }
        server.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+150) { exit(2) }
        print("Fixture ready")
        fflush(stdout)
        dispatchMain()
    }
    static func receive(_ id:UUID) {
        guard let c = clients[id] else { return }
        c.read { [weak c] (r:Request) in
            if r.action == .desktop {
                if encoder == nil {
                    let frames = Frames()
                    encoder = frames
                    frames.output = { [weak c] packet in
                        tick = packet.sequence
                        var body = packet
                        body.control = true
                        body.display = 99
                        c?.send(body) {}
                    }
                    var n:Int64 = 0
                    let t = DispatchSource.makeTimerSource(queue:frames.queue)
                    timer = t
                    t.schedule(deadline:.now(),repeating:1.0/60)
                    t.setEventHandler {
                        var px:CVPixelBuffer?
                        guard CVPixelBufferCreate(nil,1280,800,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey:[:] as [String:String]] as CFDictionary,&px)==0,let px else {exit(3)}
                        CVPixelBufferLockBaseAddress(px,[])
                        for i in 0...1 {
                            memset(CVPixelBufferGetBaseAddressOfPlane(px,i),Int32(i==0 ? 20+n%200:128),CVPixelBufferGetBytesPerRowOfPlane(px,i)*CVPixelBufferGetHeightOfPlane(px,i))
                        }
                        CVPixelBufferUnlockBaseAddress(px,[])
                        frames.submit(px,at:CMTime(value:n,timescale:60))
                        n += 1
                    }
                    t.resume()
                }
                encoder?.acknowledge(r.sequence ?? 0)
                for input in r.inputs ?? [] {
                    precondition(input.valid && r.sequence != 0)
                    if input.kind == .text { precondition(input.value == "Dimmer test") }
                    if input.kind == .key { precondition(input.value == "Return") }
                    if input.kind == .click { precondition(abs(input.x-0.5)<0.04 && abs(input.y-0.5)<0.04) }
                    received.insert(input.kind.rawValue)
                    print("Input", input.kind.rawValue, "frame",tick)
                    fflush(stdout)
                }
                if expected == received && !passed {
                    passed = true
                    print("All 10 synthetic input checks passed")
                    fflush(stdout)
                    DispatchQueue.main.asyncAfter(deadline:.now()+12) { exit(0) }
                }
                if r.inputs == nil {c?.send(DesktopPacket(control:true)) {}}
                receive(id)
            } else {
                let p = Panel(id:99,name:"Test surface",builtIn:true,active:true,brightness:50,hz:60)
                c?.send(StateReport(computer:"Dimmer Fixture",panels:[p],keyboard:10)) { receive(id) }
            }
        }
    }
}

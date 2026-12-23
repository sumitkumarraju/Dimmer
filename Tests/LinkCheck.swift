import Network
import Foundation
@main struct Test {
    static var peers = [Channel]()
    static var server: NWListener!
    static let pair = Pairing(String(repeating:"d",count:32))!
    static func main() throws {
        server = try NWListener(using:pair.parameters())
        server.newConnectionHandler = { connection in
            let session = Channel(connection)
            peers.append(session)
            session.ready = {
                session.read { (req:Request) in
                    session.send(req) { }
                }
            }
            session.start()
        }
        server.stateUpdateHandler = { state in
            if case .ready = state { run(false) }
        }
        server.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { print("timeout"); exit(1) }
        dispatchMain()
    }
    static func run(_ good:Bool) {
        let key = good ? pair : Pairing(String(repeating:"e", count:32))!
        let c = Channel(NWConnection(host:"127.0.0.1",port:server.port!, using:key.parameters()))
        peers.append(c)
        c.ended = { if good {print("valid failed");exit(1)} else {print("rejected wrong key");run(true)} }
        c.ready = {
            c.send(Request(action:.status)) { c.read { (r:Request) in
                print("response",good,r.action);exit(good ? 0:1)
            } }
        }
        c.start()
    }
}

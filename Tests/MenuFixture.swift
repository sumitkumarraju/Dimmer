import Foundation
import Network

@main class Test {
    static let panel = Panel(id:3,name:"BenQ EW270Q",builtIn:false,active:true,brightness:10,hz:200)
    static var values = [0x10:10,0x12:50,0x87:5,0x8a:50,0xdc:0,0x62:35,0x8d:2,0x94:2,0x60:19,0x86:5,0x14:5,0x72:120,0x16:100,0x18:100,0x1a:100,0xe3:0,0xcc:2,0xc9:257,0xdf:514]
    static var writes = 0
    static var key = UUID().uuidString
    static let b = BenQMenu()
    static var peers=[Channel]()
    static var l:NWListener!
    static func handle(_ request:Request)->(MonitorReply?,String?) {
        b.handle(request,panel:panel,uid:key) { command in
            let ids = command.dropFirst(2).compactMap{Int($0)}
            if command[0] == "set" {
                writes += 1
                if ids[0] != 0x87 { values[ids[0]] = ids[1] }
                return ""
            }
            return ids.compactMap{ code in values[code].map{ "DIM \(code) \($0) \(code == 0x62 ? 50:100)" } }.joined(separator:"\n")
        }
    }
    static func loop(_ c:Channel) {
        c.read { (r:Request) in
            let (menu,msg) = (r.action == .menu || r.action == .adjust) ? handle(r) : (nil,nil)
            c.send(StateReport(computer:"Menu test • simulated",panels:[panel],keyboard:15,menu:menu,error:msg)) {loop(c)}
        }
    }
    static func main() throws {
        if !CommandLine.arguments.contains("--serve") {
            func set(_ page:Int,_ code:Int,_ v:Int)->Bool {
                handle(Request(action:.adjust,id:3,level:v,group:page,code:code)).1 == nil
            }
            for g in MonitorPage.all {precondition(handle(Request(action:.menu,id:3,group:g.id)).0!.values.count>0)}
            precondition(!set(2,0x62,51) && !set(3,0x60,18) && !set(4,0xe3,1) && !set(0,0x04,1) && writes == 0)
            precondition(set(0,0x12,54) && set(2,0x62,18) && set(2,0x8d,1) && set(3,0x60,15) && set(1,0x18,85))
            precondition(!set(0,0x87,6))
            values[0xe3] = 1
            _ = handle(Request(action:.menu,id:3,group:4))
            precondition(set(4,0xe3,0) && set(4,0xe3,1))
            print("PASS pages, range and input checks, rejected resets, write verification, learning and recall")
            return
        }
        let pairing = Pairing(UUID().uuidString)!
        try pairing.key.write(toFile:"work/mock-code",atomically:true,encoding:.utf8)
        l = try NWListener(using:pairing.parameters())
        l.service = .init(name:pairing.name,type:Pairing.type)
        l.newConnectionHandler = { connection in
            let session = Channel(connection)
            peers.append(session)
            session.ready = {loop(session)}
            session.start()
        }
        l.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+600){exit(0)}
        dispatchMain()
    }
}

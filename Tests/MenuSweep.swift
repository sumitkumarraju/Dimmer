import Foundation
@main struct Sweep {
    static func main() {
        let server=BenQMenu()
        let uid=UUID().uuidString
        let panel=Panel(id:77,name:"BenQ EW270Q",builtIn:false,active:true,brightness:10,hz:200)
        var values=[Int:Int](), maxima=[Int:Int](), simulatedWrites=0
        for item in MonitorPage.all.flatMap(\.items) {
            values[item.id]=item.bounds?.lowerBound ?? item.options.keys.min() ?? 514
            maxima[item.id]=item.bounds?.upperBound ?? 255
        }
        func io(_ args:[String])->String? {
            precondition(args[1]=="dimmer")
            if args[0]=="set" {
                simulatedWrites+=1
                values[Int(args[2])!]=Int(args[3])!
                return ""
            }
            precondition(args[0]=="get" && args.count <= 6)
            return args.dropFirst(2).map{ key in
                let n = Int(key)!
                return "DIM \(key) \(values[n]!) \(maxima[n]!)"
            }.joined(separator:"\n")
        }
        var count=0, denied=0
        for page in MonitorPage.all {
            var tests=0
            func read() {
                let (r,e)=server.handle(.init(action:.menu,id:panel.id,group:page.id),panel:panel,uid:uid,io:io)
                precondition(e==nil && r?.values.count==page.items.count)
            }
            read()
            for item in page.items {
                let supported = item.bounds.map { Array($0) } ?? item.options.keys.sorted()
                if page.id==4 {
                    for n in supported {values[item.id]=n;read()}
                }
                for v in supported {
                    let (r,e)=server.handle(.init(action:.adjust,id:panel.id,level:v,group:page.id,code:item.id),panel:panel,uid:uid,io:io)
                    precondition(e==nil && r?.values[item.id]==v)
                    tests+=1
                }
                for v in [-1,65536] {
                    let w=simulatedWrites
                    let (_,e)=server.handle(.init(action:.adjust,id:panel.id,level:v,group:page.id,code:item.id),panel:panel,uid:uid,io:io)
                    precondition(e != nil && w==simulatedWrites)
                    denied+=1
                }
            }
            count+=tests
            print("PASS \(page.title) \(page.items.count) controls, \(tests) simulated values")
        }
        print("TOTAL \(count) accepted, \(denied) rejected")
    }
}

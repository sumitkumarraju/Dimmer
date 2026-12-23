import Foundation

// All calls run on Desk's serial hardware queue. Only the model-specific
// allowlist reaches the helper. Never pass client-supplied command strings.
final class BenQMenu {
    typealias IO = ([String])->String?
    private var learned = (try? JSONDecoder().decode([String:[Int:Set<Int>]].self,from:UserDefaults.standard.data(forKey:"observedMenuValues") ?? Data())) ?? [:]
    func handle(_ request:Request, panel:Panel, uid:String, io:IO) -> (MonitorReply?,String?) {
        guard !panel.builtIn, panel.active, panel.id == request.id, panel.name.uppercased().contains("EW270Q"),
              let page = MonitorPage.all.first(where: {$0.id == request.group}) else {
            return (nil,"Reconnect the BenQ EW270Q and try again.")
        }
        func read(_ items:[MonitorItem]) -> MonitorReply {
            var result = MonitorReply(display:panel.id,group:page.id,values:[:],maxima:[:],issued:request.issued)
            for offset in stride(from:0,to:items.count,by:4) {
                let batch = items.dropFirst(offset).prefix(4)
                let raw = io(["get","dimmer"]+batch.map{String($0.id)}) ?? ""
                for line in raw.split(separator:"\n") {
                    let c = line.split(separator:" ")
                    guard c.count == 4, c[0] == "DIM", let code = Int(c[1]), let value = Int(c[2]),
                          let max = Int(c[3]), value >= 0, max >= 0, let item = batch.first(where:{$0.id==code}) else {continue}
                    result.values[code] = value
                    result.maxima[code] = max
                    if page.id == 4 && item.accepts(value) && learned[uid,default:[:]][code,default:[]].insert(value).inserted {
                        UserDefaults.standard.set(try? JSONEncoder().encode(learned),forKey:"observedMenuValues")
                    }
                }
            }
            return result
        }
        if request.action == .menu {
            let result = read(page.items)
            return (result,result.values.isEmpty ? "No reply. Check DDC/CI and the active picture mode." : nil)
        }
        guard request.action == .adjust, let item = page.items.first(where:{$0.id == request.code}),
              let v = request.level, item.accepts(v) else { return (nil,"Invalid monitor control.") }
        let before = read([item])
        guard let current = before.values[item.id], item.accepts(current),
              page.id != 4 || learned[uid]?[item.id]?.contains(v) == true else {
            return (before,"This setting isn’t available in the current mode. For a learned setting, scan both positions again.")
        }
        if let range = item.bounds, let ceiling = before.maxima[item.id], ceiling > 0,
           v > min(range.upperBound,ceiling) { return (before,"Value outside the display’s range.") }
        if v == current {return (read(page.items),nil)}
        guard io(["set","dimmer",String(item.id),String(v)]) != nil else {return (before,"Monitor didn’t accept the request.")}
        Thread.sleep(forTimeInterval:item.id == 0xdc || item.id == 0x60 ? 0.42:0.14)
        let after = read(page.items)
        if after.values[item.id] != v {
            return (after,item.id == 0x60 ? "Input change sent. If the Mac lost its connection, use the monitor joystick to switch back." : "The monitor didn’t confirm this change. Some settings depend on color mode, HDR or input.")
        }
        return (after,nil)
    }
}

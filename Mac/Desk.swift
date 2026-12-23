import AppKit
import Foundation
import IOKit

private func closedLid() -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { return false }
    defer { IOObjectRelease(service) }
    return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
}

private func tool(_ path: String, _ args: [String]) -> String? {
    let job = Process()
    let pipe = Pipe()
    job.executableURL = URL(fileURLWithPath: path)
    job.arguments = args
    job.standardOutput = pipe
    job.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    job.terminationHandler = { _ in done.signal() }
    do { try job.run() } catch { return nil }
    if done.wait(timeout: .now() + 3) == .timedOut {
        if job.isRunning { job.terminate() }
        return nil
    }
    guard job.terminationStatus == 0 else { return nil }
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func uuid(_ id: UInt32) -> String? {
    guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
    return CFUUIDCreateString(nil, u) as String
}

private struct Saved: Codable {
    var panel: Panel
    var uuid: String
}

final class Desk {
    private let queue = DispatchQueue(label: "Dimmer.hardware", qos: .userInitiated)
    private var removed: [Saved] = (try? JSONDecoder().decode([Saved].self, from: UserDefaults.standard.data(forKey: "removed") ?? Data())) ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(removed), forKey: "removed") }
    }
    private var maximum = [String:Int]()
    private var beforeSleep: Int?
    private let benq = BenQMenu()
    private let retina = RetinaController()
    private var menuReply:MonitorReply?
    private var suppressPoll = Date.distantPast
    private var lastReading = [String:Int]()

    private func active() -> [Panel] {
        DispatchQueue.main.sync {
            NSScreen.screens.compactMap { s -> Panel? in
                guard let num = s.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { return nil }
                let id = num.uint32Value
                let built = CGDisplayIsBuiltin(id) != 0
                let rate = CGDisplayCopyDisplayMode(id)?.refreshRate ?? 0
                return Panel(id:id, name:built ? "MacBook" : s.localizedName, builtIn:built, active:true,
                             brightness:nil, hz:Int(rate.rounded()))
            }.sorted { $0.builtIn && !$1.builtIn }
        }
    }
    private func ddc(_ uid: String, _ args:[String]) -> String? {
        guard let path = Bundle.main.path(forResource:"m1ddc",ofType:nil) else { return nil }
        return tool(path, ["display", uid] + args)
    }
    private func read(_ p: Panel) -> Int? {
        if p.builtIn {
            let n = Int(panelLight(p.id))
            return (0...100).contains(n) ? n : nil
        }
        guard let uid = uuid(p.id) else { return nil }
        if Date() < suppressPoll || CGDisplayIsAsleep(p.id) != 0 { return lastReading[uid] }
        if maximum[uid] == nil {
            guard let m = Int(ddc(uid,["max","luminance"]) ?? ""), m > 0 else { return nil }
            maximum[uid] = m
        }
        guard let m = maximum[uid], let current = Int(ddc(uid,["get","luminance"]) ?? ""),
              (0...m).contains(current) else { return nil }
        let percent = Int((Double(current) * 100 / Double(m)).rounded())
        lastReading[uid] = percent
        return percent
    }
    private func write(_ p: Panel, _ v: Int) -> Bool {
        if p.builtIn { return setPanelLight(p.id,Int32(v)) }
        guard let uid = uuid(p.id), let m = maximum[uid] else { return false }
        return ddc(uid,["set","luminance",String((v*m+50)/100)]) != nil
    }
    private func syncRemoved(_ screens:[Panel]) {
        let live = Set(screens.compactMap { uuid($0.id) })
        if removed.contains(where: { live.contains($0.uuid) }) { removed.removeAll { live.contains($0.uuid) } }
    }
    private func reconnect(_ saved: Saved) -> Bool {
        var id = saved.panel.id
        if let key = CFUUIDCreateFromString(nil, saved.uuid as CFString) {
            let current = CGDisplayGetDisplayIDFromUUID(key)
            if current != 0 { id = current }
        }
        if let current = uuid(id), current != saved.uuid { return false }
        guard switchPanel(id,true) else { return false }
        return waitFor(saved.uuid, online:true)
    }
    private func waitFor(_ key:String, online:Bool) -> Bool {
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval:0.12)
            if active().contains(where:{ uuid($0.id) == key }) == online { return true }
        }
        return false
    }
    private func wake() -> String? {
        suppressPoll = .distantPast
        if let n = beforeSleep, setKeyLight(Int32(n)) { beforeSleep = nil }
        return tool("/usr/bin/caffeinate",["-u","-t","1"]) == nil ? "Couldn’t request display wake." : nil
    }
    private func perform(_ r: Request, _ live: [Panel]) -> String? {
        let invalid = "Refresh and try again. The display configuration changed."
        let v = r.level ?? -1
        let target = live.first { $0.id == r.id }
        switch r.action {
        case .desktop: return "Use Screen remote."
        case .status: return nil
        case .retina:
            guard let p = target, p.builtIn, !closedLid() else {return invalid}
            return retina.control(r,id:p.id,queue:queue)
        case .menu, .adjust:
            guard let p = target, let uid = uuid(p.id), CGDisplayIsAsleep(p.id) == 0 else { return invalid }
            let (reply,issue) = benq.handle(r,panel:p,uid:uid) { self.ddc(uid,$0) }
            menuReply = reply
            return issue
        case .keyboard:
            guard (0...100).contains(v), setKeyLight(Int32(v)) else { return "Keyboard brightness is unavailable." }
            beforeSleep = nil
        case .brightness:
            guard let p = target, (0...100).contains(v) else { return invalid }
            if !write(p,v) { return "Brightness change failed. Check DDC/CI on the monitor." }
        case .disconnect:
            guard let p = target, let uid = uuid(p.id) else { return invalid }
            if p.builtIn && !retina.revert() {return "Revert your display preview before disconnecting."}
            guard live.contains(where: { $0.id != p.id && CGDisplayIsActive($0.id) != 0 && CGDisplayIsInMirrorSet($0.id) == 0 }) else {
                return "Keep one independent display connected. Use Sleep for all screens."
            }
            if let laptop = live.first(where: { $0.builtIn && $0.id != p.id }), panelLight(laptop.id) == 0 {
                guard setPanelLight(laptop.id,35) else { return "Brighten the MacBook first." }
            }
            var off = p
            off.active = false
            removed.append(Saved(panel:off,uuid:uid))
            guard switchPanel(p.id,false), waitFor(uid,online:false) else { return "macOS couldn’t disconnect this screen." }
        case .connect:
            guard let item = removed.first(where:{ $0.panel.id == r.id }) else { return invalid }
            if !reconnect(item) { return "Check the display cable and power, then try Restore." }
        case .sleep, .lightsOut:
            if r.action == .lightsOut && !closedLid() && keyLight() >= 0 {
                let now = Int(keyLight())
                guard now >= 0, setKeyLight(0) else { return "Couldn’t turn off the keyboard." }
                if now > 0 { beforeSleep = now }
            }
            suppressPoll = Date().addingTimeInterval(5)
            if tool("/usr/bin/pmset",["displaysleepnow"]) == nil {
                _ = wake()
                return "macOS declined display sleep."
            }
        case .wake:
            let message = wake()
            for p in active() where p.builtIn && panelLight(p.id)==0 { _ = retina.restoreBrightness(p.id) }
            return message
        case .restore:
            let issue = wake()
            _ = retina.revert()
            var failed = false
            for saved in removed where !reconnect(saved) { failed = true }
            for p in active() where p.builtIn && panelLight(p.id) == 0 { _ = retina.restoreBrightness(p.id) }
            if failed { return "A screen didn’t reconnect. Check its cable or reopen the lid." }
            return issue
        }
        return nil
    }
    func run(_ request:Request, completion:@escaping (StateReport)->Void) {
        queue.async { [self] in
            let screens = active()
            syncRemoved(screens)
            menuReply = nil
            let error = perform(request,screens)
            var result = active()
            syncRemoved(result)
            for i in result.indices {
                result[i].brightness = read(result[i])
                if result[i].builtIn { result[i].retina = retina.state(result[i].id) }
            }
            result += removed.map(\.panel)
            let lid = closedLid()
            let k = lid ? -1 : Int(keyLight())
            let report = StateReport(computer:Host.current().localizedName ?? "MacBook",panels:result,
                                     keyboard:(0...100).contains(k) ? k:nil, lidClosed:lid, menu:menuReply, error:error)
            DispatchQueue.main.async { completion(report) }
        }
    }
}

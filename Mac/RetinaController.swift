import CoreGraphics
import Foundation

// Serialised by Desk's hardware queue.
final class RetinaController {
    private var previous:(screen:UInt32,mode:CGDisplayMode,token:UUID)?
    private var lastLit:[UInt32:Int32]=[:]
    private func modes(_ id:UInt32) -> [CGDisplayMode] {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String:true] as CFDictionary
        guard let available = CGDisplayCopyAllDisplayModes(id,opts) as? [CGDisplayMode],
              let standard = available.first(where:{$0.ioFlags & 4 != 0}) ?? CGDisplayCopyDisplayMode(id) else {return []}
        let aspect=Double(standard.width)/Double(standard.height)
        return available.filter { m in
            m.isUsableForDesktopGUI() && m.pixelWidth == m.width*2 && m.width >= 960 && m.height>0 &&
            abs(Double(m.width)/Double(m.height)-aspect)<0.004 && m.refreshRate>=30
        }.sorted { a,b in a.width == b.width ? a.refreshRate > b.refreshRate : a.width < b.width }
    }
    func state(_ id:UInt32) -> RetinaSettings? {
        guard CGDisplayIsBuiltin(id) != 0,let current=CGDisplayCopyDisplayMode(id) else {return nil}
        let list=modes(id).map{RetinaMode(id:Int($0.ioDisplayModeID),width:$0.width,height:$0.height,rate:$0.refreshRate)}
        func flag(_ option:Int32) -> Bool? {
            let v=readColorControl(id,option)
            return v < 0 ? nil:v != 0
        }
        let strength=Int(readColorControl(id,4))
        let n=panelLight(id)
        if n>0 {lastLit[id]=n}
        return RetinaSettings(modes:list,current:Int(current.ioDisplayModeID),automatic:flag(1),trueTone:flag(2),night:flag(3),warmth:strength>=0 ? strength:nil,preview:previous?.screen == id)
    }
    func restoreBrightness(_ id:UInt32) -> Bool {
        setPanelLight(id,lastLit[id] ?? 35)
    }
    @discardableResult
    func revert() -> Bool {
        guard let last = previous else {return true}
        guard CGDisplayIsBuiltin(last.screen) != 0, CGDisplaySetDisplayMode(last.screen,last.mode,nil) == .success else {return false}
        previous=nil
        return true
    }
    func control(_ r:Request, id:UInt32, queue:DispatchQueue) -> String? {
        guard CGDisplayIsBuiltin(id) != 0, CGDisplayIsOnline(id) != 0, let n=r.level, let op=r.code else { return "Open the MacBook and try again." }
        switch op {
        case 1...4:
            guard (0...(op == 4 ? 100:1)).contains(n), setColorControl(id,Int32(op),Int32(n)) else {return "macOS couldn’t change this setting."}
            for _ in 0..<6 {
                Thread.sleep(forTimeInterval:0.1)
                if readColorControl(id,Int32(op)) == n {return nil}
            }
            return "macOS didn’t confirm the new setting."
        case 5:
            if n==1 {
                let now=panelLight(id)
                if now>0 {lastLit[id]=now}
                return setPanelLight(id,0) ? nil : "Couldn’t dim the MacBook screen."
            }
            return restoreBrightness(id) ? nil : "Couldn’t restore brightness."
        case 6:
            guard previous == nil, let old=CGDisplayCopyDisplayMode(id),
                  let new=modes(id).first(where:{Int($0.ioDisplayModeID)==n}) else {return "That display mode is unavailable. Finish any pending preview first."}
            if old.ioDisplayModeID == new.ioDisplayModeID {return nil}
            guard CGDisplaySetDisplayMode(id,new,nil) == .success else {return "macOS declined this display mode."}
            let token=UUID()
            previous=(id,old,token)
            queue.asyncAfter(deadline:.now()+20) { [weak self] in
                guard let self, self.previous?.token==token else {return}
                self.revert()
            }
            Thread.sleep(forTimeInterval:0.3)
            guard CGDisplayCopyDisplayMode(id)?.ioDisplayModeID == new.ioDisplayModeID else {
                revert()
                return "The display didn’t switch modes."
            }
            return nil
        case 7:
            guard previous?.screen==id else {return "The preview ended."}
            if n==1 {previous=nil;return nil}
            return revert() ? nil : "Couldn’t revert the preview. Open Displays on the Mac."
        default: return "Unknown display control."
        }
    }
}

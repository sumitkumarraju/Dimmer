import SwiftUI
import ScreenCaptureKit
import ApplicationServices
import CoreMedia
import CoreImage

final class ScreenShare: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var live = false
    @Published private(set) var captureOK = false
    @Published private(set) var inputOK = false
    private var owner: UUID?
    private var stream: SCStream?
    private var frames: Frames?
    private var display: CGDirectDisplayID?
    private var bounds = CGRect.zero
    @Published private(set) var remembered = UserDefaults.standard.bool(forKey:"allowPairedRemote")
    private var locked = false
    private var finish: ((DesktopPacket)->Void)?
    private var lastActivity = Date()
    private var held: CGPoint?
    private var lastDrag = Date()
    private var timer: Timer?
    private var sent: UInt64 = 0
    private var allowInput = false

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(self,selector:#selector(interrupted(_:)),name:event,object:nil)
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(interrupted(_:)),
            name:Notification.Name("com.apple.screenIsLocked"),object:nil)
        enabled = remembered
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(unlocked(_:)),name:Notification.Name("com.apple.screenIsUnlocked"),object:nil)
        ws.addObserver(self,selector:#selector(unlocked(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        ws.addObserver(self,selector:#selector(unlocked(_:)),name:NSWorkspace.screensDidWakeNotification,object:nil)
        timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            guard let self, self.enabled else { return }
            self.refresh()
            if self.held != nil && Date().timeIntervalSince(self.lastDrag) > 3 { self.release() }
            if self.owner != nil && (!self.captureOK || Date().timeIntervalSince(self.lastActivity) > 7) { self.endSession() }
            if self.owner == nil && !self.remembered && Date().timeIntervalSince(self.lastActivity) > 120 { self.stop() }
        }
    }
    func refresh() {
        let screen = CGPreflightScreenCaptureAccess(), input = AXIsProcessTrusted()
        if captureOK != screen { captureOK = screen }
        if inputOK != input { inputOK = input }
    }
    func enable(remember:Bool = false) {
        refresh()
        guard captureOK else { return }
        lastActivity = Date()
        enabled = true
        remembered = remember
        UserDefaults.standard.set(remember,forKey:"allowPairedRemote")
    }
    func disconnected(_ id:UUID) { if owner == id { endSession() } }
    private func resetStream() {
        release()
        if let stream { stream.stopCapture { _ in } }
        stream = nil
        display = nil
        frames = nil
        sent = 0
        allowInput = false
        live = false
    }
    @objc private func interrupted(_ notification:Notification) { locked = true; endSession() }
    @objc private func unlocked(_ notification:Notification) { locked = false }
    func stop() {
        remembered = false
        UserDefaults.standard.set(false,forKey:"allowPairedRemote")
        endSession()
    }
    private func endSession() {
        enabled = remembered
        owner = nil
        resetStream()
        finish?(.init(message:"Sharing ended."))
        finish = nil
    }
    func handle(_ request:Request, from id:UUID, reply:@escaping (DesktopPacket)->Void) {
        guard request.video == true else { reply(.init(message:"Update Dimmer on the iPhone to version 1.4.")); return }
        let session = CGSessionCopyCurrentDictionary() as? [String:Any]
        guard !locked, session?["CGSSessionScreenIsLocked"] as? Bool != true else {
            reply(.init(message:"Unlock the Mac to use Screen remote.")); return
        }
        guard enabled else { reply(.init(message:"On your Mac, open Dimmer Mac and select Allow paired devices. Then tap Connect.")); return }
        guard owner == nil || owner == id else { reply(.init(message:"Another device is already viewing this Mac.")); return }
        guard let screen = request.id, CGDisplayIsActive(screen) != 0, CGDisplayIsAsleep(screen) == 0 else {
            reply(.init(message:"Wake this screen or choose another display.")); return
        }
        owner = id
        finish = reply
        lastActivity = Date()
        let rect = CGDisplayBounds(screen)
        if display != screen || bounds != rect {
            resetStream()
            let sink = Frames()
            sink.keepAlive()
            frames = sink
            display = screen
            bounds = rect
            sink.output = { [weak self,weak sink] packet in
                guard let self, let sink, self.frames === sink, self.owner == id else {return}
                var frame = packet
                frame.display = screen
                frame.control = self.inputOK
                self.sent = frame.sequence
                self.allowInput = frame.control
                reply(frame)
            }
            sink.failure = { [weak self, weak sink] in
                if let self, let sink, self.frames === sink { self.endSession() }
            }
            Task { @MainActor in
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                    guard self.frames === sink, let d = content.displays.first(where: { $0.displayID == screen }) else {
                        reply(.init(message:"Display unavailable.")); return
                    }
                    let hidden = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                    let filter = SCContentFilter(display:d,excludingApplications:hidden,exceptingWindows:[])
                    let config = SCStreamConfiguration()
                    let scale = min(1,1344 / max(rect.width,rect.height))
                    config.width = max(2,Int(rect.width * scale) / 2 * 2)
                    config.height = max(2,Int(rect.height * scale) / 2 * 2)
                    config.minimumFrameInterval = CMTime(value:1,timescale:60)
                    config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                    config.queueDepth = 5
                    config.capturesAudio = false
                    config.showsCursor = true
                    let stream = SCStream(filter:filter,configuration:config,delegate:sink)
                    try stream.addStreamOutput(sink,type:.screen,sampleHandlerQueue:sink.queue)
                    self.stream = stream
                    try await stream.startCapture()
                    guard self.frames === sink else {
                        try? await stream.stopCapture()
                        reply(.init(message:"Sharing ended.")); return
                    }
                    self.live = true
                    reply(.init(control:self.inputOK))
                } catch {
                    if self.frames === sink { self.finish = nil; self.endSession() }
                    reply(.init(message:"Check Screen Recording access for Dimmer Mac, reopen it and enable sharing again."))
                }
            }
            return
        }
        guard let frames else {return}
        let serial = request.sequence ?? 0
        frames.acknowledge(serial)
        let inputs = request.inputs ?? []
        let trusted = inputOK && (inputs.isEmpty || AXIsProcessTrusted())
        if live && trusted && allowInput && serial > 0 && serial <= sent && inputs.count <= 24 && inputs.allSatisfy(\.valid) {
            for item in inputs { apply(item) }
        } else if !trusted { release() }
        if inputs.isEmpty && request.inputs == nil { reply(.init(control:trusted)) }
    }

    private func mouse(_ type: CGEventType,_ point: CGPoint,_ button: CGMouseButton = .left,_ clicks: Int64 = 1) {
        let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:button)
        event?.setIntegerValueField(.mouseEventClickState,value:clicks)
        event?.post(tap:.cghidEventTap)
    }
    private func release() {
        if let held { mouse(.leftMouseUp,held) }
        held = nil
    }
    private func apply(_ action:DesktopAction) {
        let p = CGPoint(x:bounds.minX + action.x * (bounds.width-1),y:bounds.minY + action.y * (bounds.height-1))
        switch action.kind {
        case .move: mouse(.mouseMoved,p)
        case .click, .twice, .right:
            release()
            mouse(.mouseMoved,p)
            if action.kind == .right {
                mouse(.rightMouseDown,p,.right)
                mouse(.rightMouseUp,p,.right)
            } else {
                mouse(.leftMouseDown,p)
                mouse(.leftMouseUp,p)
                if action.kind == .twice { mouse(.leftMouseDown,p,.left,2); mouse(.leftMouseUp,p,.left,2) }
            }
        case .down:
            release()
            mouse(.mouseMoved,p)
            mouse(.leftMouseDown,p)
            held = p
            lastDrag = Date()
        case .drag:
            if held != nil { mouse(.leftMouseDragged,p); held = p; lastDrag = Date() }
        case .up: if held != nil { held = p; release() }
        case .scroll:
            mouse(.mouseMoved,p)
            let event = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:Int32(action.dy),wheel2:0,wheel3:0)
            event?.location = p
            event?.post(tap:.cghidEventTap)
        case .key, .text:
            if action.kind == .key, let code = DesktopAction.keys[action.value] {
                for pressed in [true,false] {
                    let event = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:pressed)
                    event?.flags = []
                    event?.post(tap:.cghidEventTap)
                }
            } else if action.kind == .text {
                for character in action.value {
                    let chars = Array(String(character).utf16)
                    guard chars.count <= 20 else { continue }
                    for pressed in [true,false] {
                        let event = CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:pressed)
                        event?.flags = []
                        event?.keyboardSetUnicodeString(stringLength:chars.count,unicodeString:chars)
                        event?.post(tap:.cghidEventTap)
                    }
                }
            }
        }
    }
}

struct ShareControls: View {
    @ObservedObject var share:ScreenShare
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label("Screen remote",systemImage:"rectangle.on.rectangle").font(.headline)
                Spacer()
                if share.enabled {
                    Button("Stop sharing",role:.destructive) { share.stop() }
                } else {
                    Button("Allow paired devices") { share.enable(remember:true) }
                        .disabled(!share.captureOK)
                }
            }
            Text(share.live ? (share.inputOK ? "Your paired iPhone can see and control this desktop." : "Sharing with your iPhone in view-only mode.") : (share.enabled ? "Ready. Paired devices can reconnect until you stop sharing." : "Remember access for paired devices. They can see the desktop and use the mouse and keyboard while this Mac is unlocked."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                if !share.captureOK {
                    Button("Allow screen recording") {
                        if !CGRequestScreenCaptureAccess() { settings("ScreenCapture") }
                        share.refresh()
                    }
                }
                if !share.inputOK {
                    Button("Allow mouse & keyboard") {
                        let options = ["AXTrustedCheckOptionPrompt":true] as CFDictionary
                        if !AXIsProcessTrustedWithOptions(options) { settings("Accessibility") }
                        share.refresh()
                    }
                }
            }
        }.onAppear { share.refresh() }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in share.refresh() }
            .onReceive(Timer.publish(every:2,on:.main,in:.common).autoconnect()) { _ in
                if NSApp.isActive && !share.enabled { share.refresh() }
            }
    }
    private func settings(_ pane: String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) { NSWorkspace.shared.open(url) }
    }
}

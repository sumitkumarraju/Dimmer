import SwiftUI

let amber = Color(red:1,green:0.77,blue:0.38)
let tile = Color(red:0.12,green:0.14,blue:0.19)
let night = Color(red:0.05,green:0.06,blue:0.09)

struct Primary:ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(night).frame(maxWidth:.infinity).frame(minHeight:56)
            .background(amber,in:RoundedRectangle(cornerRadius:19))
            .scaleEffect(configuration.isPressed ? 0.98:1)
    }
}

@main struct Dimmer:App {
    @StateObject private var link = Remote()
    @Environment(\.scenePhase) private var phase
    var body:some Scene {
        WindowGroup {
            Home(link:link).preferredColorScheme(.dark).tint(amber)
                .onChange(of:phase,initial:true) { _,value in
                    if value == .active { link.resume() }
                    if value == .background { link.pause() }
                }
                .onAppear {
                    #if targetEnvironment(simulator) && DEBUG
                    let url = URL.documentsDirectory.appending(path:"sim-pair.txt")
                    if let secret = try? String(contentsOf:url,encoding:.utf8) {
                        try? FileManager.default.removeItem(at:url)
                        link.save(secret)
                    }
                    #endif
                }
        }
    }
}

struct Home:View {
    @ObservedObject var link:Remote
    @State private var disconnect:Panel?
    @State private var selectedMonitor:Panel?
    @State private var desktop:Panel?
    @State private var forget = false
    var body:some View {
        ZStack {
            night.ignoresSafeArea()
            RadialGradient(colors:[Color(red:0.15,green:0.19,blue:0.28),night],center:.topLeading,
                           startRadius:0,endRadius:460).ignoresSafeArea()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        VStack(alignment:.leading,spacing:6) {
                            Text("Dimmer").font(.system(.largeTitle,design:.rounded,weight:.bold))
                            if let report = link.report {
                                HStack(spacing:7) {
                                    Circle().fill(.mint).frame(width:8,height:8)
                                    Text(report.computer).font(.subheadline.weight(.medium))
                                }.foregroundStyle(.secondary).accessibilityLabel("Connected to \(report.computer)")
                            }
                        }
                        Spacer()
                        if link.pair != nil {
                            Menu {
                                Button("Reconnect",systemImage:"arrow.clockwise") { link.resume() }
                                if link.report != nil {
                                    Button("Restore displays",systemImage:"display.2") { link.perform(.init(action:.restore)) }
                                }
                                Button("Forget Mac",systemImage:"trash",role:.destructive) { forget = true }
                            } label: {
                                Image(systemName:"ellipsis").font(.title3.bold()).frame(width:46,height:46)
                                    .background(.white.opacity(0.08),in:Circle())
                            }.accessibilityLabel("Connection options")
                        }
                    }.padding(.bottom,6)
                    if let r = link.report { controls(r) }
                    else if link.pair == nil { PairView(link:link) }
                    else { waiting }
                }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:580)
            }.scrollDismissesKeyboard(.interactively)
        }.fullScreenCover(item:$desktop) { panel in
            DesktopView(link:link, initial:panel)
        }.sheet(item:$selectedMonitor) { p in
            if p.builtIn { MacBookView(link:link,screen:p.id) }
            else { MonitorView(link:link,panel:p) }
        }
        .alert("Dimmer",isPresented:Binding(get:{ link.error != nil },set:{ if !$0 { link.error = nil } })) {
            Button("OK") { link.error = nil }
        } message: { Text(link.error ?? "") }
        .confirmationDialog("Disconnect \(disconnect?.name ?? "screen")?",isPresented:Binding(get:{disconnect != nil},set:{ if !$0 {disconnect = nil} }),titleVisibility:.visible,presenting:disconnect) { panel in
            Button("Disconnect screen",role:.destructive) { link.perform(.init(action:.disconnect,id:panel.id)) }
        } message:{ _ in Text("macOS will move windows to the other display. Tap Reconnect to bring this one back.") }
        .confirmationDialog("Forget this Mac?",isPresented:$forget,titleVisibility:.visible) {
            Button("Forget Mac",role:.destructive) { link.forget() }
        } message: { Text("You’ll need its pairing code again.") }
    }
    var waiting:some View {
        VStack(spacing:22) {
            ProgressView().controlSize(.large).padding(.top,100)
            Text(link.status).font(.title2.bold())
            Text("Keep Dimmer Mac running and both devices on the same Wi-Fi. Check Local Network access in Settings. If you reset the code, forget this Mac and pair again.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try again") { link.resume() }.buttonStyle(Primary())
            Button("Forget Mac") { forget = true }
        }.padding()
    }
    @ViewBuilder func controls(_ report:StateReport) -> some View {
        let count = report.panels.filter(\.active).count
        if let panel = report.panels.first(where: { $0.active && $0.builtIn }) ?? report.panels.first(where: { $0.active }) {
            Button { desktop = panel } label: {
                HStack {
                    Label("Screen remote",systemImage:"rectangle.on.rectangle").font(.headline)
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption.bold())
                }.padding(.horizontal,18).frame(height:56).background(amber.opacity(0.12),in:RoundedRectangle(cornerRadius:19))
            }.accessibilityLabel("Screen remote")
        }
        ForEach(report.panels) { p in
            let detail = p.active ? (p.builtIn ? "Built-in display":"External display") + (p.hz > 0 ? " · \(p.hz) Hz":""):"Disconnected"
            LightCard(title:p.name,detail:detail,icon:p.builtIn ? "laptopcomputer":"display",
                      menu:p.active && (p.builtIn || p.name.uppercased().contains("EW270Q")) ? { selectedMonitor = p } : nil,
                      menuTitle:p.builtIn ? "MacBook display":"Monitor menu",
                      value:p.brightness,active:p.active,canToggle:true,keyboard:false,onlyDisplay:count == 1 && p.active,
                      toggle:{
                          if p.active && count == 1 { link.perform(.init(action:.sleep)) }
                          else if p.active { disconnect = p }
                          else { link.perform(.init(action:.connect,id:p.id)) }
                      }, set:{ link.perform(.init(action:.brightness,id:p.id,level:$0)) })
        }
        LightCard(title:"Keyboard",detail:report.lidClosed == true ? "Lid closed":"Backlight",icon:"keyboard",value:report.keyboard,
                  active:(report.keyboard ?? 0) > 0,canToggle:report.keyboard != nil,keyboard:true,
                  toggle:{ link.perform(.init(action:.keyboard,level:(report.keyboard ?? 0) > 0 ? 0:(link.lastKeyboard > 0 ? link.lastKeyboard:40))) },
                  set:{ link.perform(.init(action:.keyboard,level:$0)) })
        HStack(spacing:12) {
            Button { link.perform(.init(action:.sleep)) } label: { shortcut("Sleep displays","moon.stars") }
            Button { link.perform(.init(action:.wake)) } label: { shortcut("Wake","sunrise") }
        }
        Button { link.perform(.init(action:.lightsOut)) } label: {
            Label("Lights out",systemImage:"moon.fill")
        }.buttonStyle(Primary())
        Text("Lights out sleeps all displays and turns off the keyboard backlight. Tap Wake to bring them back.")
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:.infinity)
    }
    func shortcut(_ title:String,_ symbol:String) -> some View {
        Label(title,systemImage:symbol).font(.subheadline.weight(.semibold))
            .frame(maxWidth:.infinity).frame(minHeight:54).background(tile,in:RoundedRectangle(cornerRadius:18))
    }
}

struct LightCard:View {
    let title:String
    let detail:String
    let icon:String
    var menu:(()->Void)? = nil
    var menuTitle = "Monitor menu"
    let value:Int?
    let active:Bool
    let canToggle:Bool
    let keyboard:Bool
    var onlyDisplay = false
    let toggle:()->Void
    let set:(Int)->Void
    @State private var drag:Double?
    @State private var lastSent = Date.distantPast
    @State private var settling:Task<Void,Never>?
    var body:some View {
        VStack(spacing:12) {
            HStack(spacing:11) {
                Image(systemName:icon).font(.system(size:24,weight:.medium)).frame(width:34)
                    .foregroundStyle(active ? amber:.secondary)
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                if canToggle {
                    Button(action:toggle) {
                        if active || keyboard {
                            Image(systemName:onlyDisplay ? "moon.fill":"power").font(.headline).foregroundStyle(active ? amber:.white)
                                .frame(width:44,height:44).background((active ? amber:.white).opacity(0.1),in:Circle())
                        } else {
                            Text("Reconnect").font(.subheadline.bold()).frame(minHeight:44)
                        }
                    }.accessibilityLabel(onlyDisplay ? "Sleep display" : keyboard ? (active ? "Turn off keyboard light":"Turn on keyboard light") : (active ? "Disconnect \(title)":"Reconnect \(title)"))
                }
            }
            if active || keyboard {
                if let value {
                    let v = drag ?? Double(value)
                    HStack(spacing:12) {
                        Image(systemName:keyboard ? "light.min":"sun.min").font(.body).foregroundStyle(.secondary)
                        Slider(value:Binding(get:{v},set:{ n in
                            settling?.cancel()
                            drag = n
                            if Date().timeIntervalSince(lastSent) > 0.16 {
                                lastSent = Date()
                                set(Int(n))
                            }
                            settling = Task { @MainActor in
                                try? await Task.sleep(for:.milliseconds(200))
                                guard !Task.isCancelled else { return }
                                set(Int(n))
                                try? await Task.sleep(for:.milliseconds(800))
                                if !Task.isCancelled { drag = nil }
                            }
                        }),in:0...100,step:1)
                        .accessibilityLabel("\(title) brightness").accessibilityValue("\(Int(v)) percent")
                        Text("\(Int(v))%").monospacedDigit().font(.subheadline.weight(.semibold)).frame(minWidth:44,alignment:.trailing)
                    }
                } else {
                    Text(keyboard ? (detail == "Lid closed" ? "Open your MacBook to control its screen and keyboard." : "Backlight unavailable"):"Brightness unavailable. Check DDC/CI.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let menu {
                Divider()
                Button(action:menu) {
                    HStack {
                        Label(menuTitle,systemImage:"slider.horizontal.3")
                        Spacer()
                        Image(systemName:"chevron.right").font(.caption.bold())
                    }.font(.subheadline.weight(.semibold)).frame(minHeight:36).contentShape(Rectangle())
                }
            }
        }.padding(17).background(tile,in:RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(.white.opacity(0.055),lineWidth:1))
    }
}

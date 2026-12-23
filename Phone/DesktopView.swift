import SwiftUI

struct DesktopView: View {
    @ObservedObject var link:Remote
    @StateObject private var client = DesktopLink()
    @State private var screen:Panel
    @State private var mode = ToolMode.pointer
    @State private var typing = false
    @State private var draft = ""
    @FocusState private var focused:Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var height
    init(link:Remote,initial:Panel) {
        self.link = link
        _screen = State(initialValue:initial)
    }
    private func endTyping() { focused = false; typing = false; draft = "" }
    private func connect() { client.connect(link.pair,screen.id) }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Circle().fill(client.image == nil ? amber : .mint).frame(width:8,height:8)
                let screens = link.report?.panels.filter(\.active) ?? []
                if screens.count > 1 || !screens.contains(where:{ $0.id == screen.id }) {
                    Menu {
                        ForEach(screens) { next in
                            Button(next.name) {
                                endTyping()
                                screen = next
                                if client.message == nil { client.select(next.id) }
                                else { client.connect(link.pair,next.id) }
                            }
                        }
                    } label: { Label(screen.name,systemImage:"display.2") }
                } else { Text(screen.name).font(.headline).lineLimit(1) }
                Spacer()
                if client.image != nil {
                    Text(client.fps > 0 ? "\(client.fps) fps":"Live").monospacedDigit().font(.caption).foregroundStyle(.mint)
                }
                Button("Done") { client.stop(); dismiss() }.fontWeight(.semibold).frame(minHeight:44)
            }.padding(.horizontal,18)
            if phase == .active, let image = client.image {
                DesktopCanvas(image:image,mode:mode,send:client.send)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                if client.control {
                    if typing { keyboard }
                    else { toolbar }
                } else {
                    Text("View only · Allow mouse & keyboard in Dimmer Mac to interact.")
                        .font(.footnote).foregroundStyle(amber).padding(12)
                }
            } else if let problem = client.message {
                ScrollView {
                    VStack(spacing:18) {
                        Image(systemName:"rectangle.on.rectangle").font(.system(size:42)).foregroundStyle(amber)
                        Text("Screen remote").font(.title.bold())
                        Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                        Button("Connect") { connect() }.buttonStyle(Primary())
                    }.padding(24).frame(maxWidth:430)
                }.defaultScrollAnchor(.center)
            } else {
                Spacer()
                ProgressView("Connecting to your Mac…")
                Spacer()
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color.black.ignoresSafeArea()).preferredColorScheme(.dark).tint(amber)
            .onAppear { if phase == .active { connect() } }
            .onDisappear { client.stop(); endTyping() }
            .onChange(of:phase) { _,new in
                if new != .active { client.stop("Sharing paused."); endTyping() } else {connect()}
            }
            .onChange(of:client.control) { _,value in if !value { endTyping() } }
    }
    private var toolbar:some View {
        VStack(spacing:8) {
            if height != .compact {
                Text("Tap to click · Hold to right-click\nPinch to zoom · Pan with two fingers")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            HStack(spacing:5) {
                ForEach(ToolMode.allCases,id:\.self) { tool in
                    Button {
                        mode = tool
                    } label: {
                        VStack(spacing:4) {
                            Image(systemName:tool.icon).font(.headline)
                            if height != .compact { Text(tool.rawValue).font(.caption.bold()) }
                        }.frame(maxWidth:.infinity,minHeight:46)
                            .foregroundStyle(mode == tool ? night : .white)
                            .background(mode == tool ? amber : tile,in:RoundedRectangle(cornerRadius:14))
                    }.accessibilityLabel(tool.rawValue)
                }
                Button {
                    typing = true
                    focused = true
                } label: {
                    Image(systemName:"keyboard").font(.title2).frame(maxWidth:.infinity,minHeight:46)
                        .background(tile,in:RoundedRectangle(cornerRadius:14))
                }.accessibilityLabel("Keyboard")
            }
        }.padding(.horizontal,14).padding(.vertical,height == .compact ? 2 : 12)
    }
    private var keyboard:some View {
        VStack(spacing:4) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(["Esc","Tab","←","↑","↓","→","Delete","Return"],id:\.self) { key in
                        Button(key) { client.send(.init(kind:.key,value:key)) }.buttonStyle(.bordered)
                    }
                }
            }
            HStack {
                TextField("Type on Mac",text:$draft).textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.send).focused($focused).onSubmit { sendDraft() }
                    .onChange(of:draft) { _,value in if value.utf16.count > 256 { draft = String(decoding:value.utf16.prefix(256),as:UTF16.self) } }
                Button("Send") { sendDraft() }.disabled(draft.isEmpty || draft.utf16.count > 256)
                Button { endTyping() } label: { Image(systemName:"keyboard.chevron.compact.down").frame(width:44,height:44) }
                    .accessibilityLabel("Hide keyboard")
            }
        }.padding(.horizontal,12)
    }
    private func sendDraft() {
        let input = DesktopAction(kind:.text,value:draft)
        if input.valid { client.send(input); draft = "" }
        focused = true
    }
}

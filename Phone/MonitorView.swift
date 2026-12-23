import SwiftUI

private struct LearnedPair:Codable,Identifiable {
    var id = UUID()
    let code:Int
    let name:String
    let first:Int
    let second:Int
    let firstName:String
    let secondName:String
}

struct MonitorView:View {
    @ObservedObject var link:Remote
    let panel:Panel
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var reply:MonitorReply?
    @State private var pending:UUID?
    @State private var problem:String?
    @State private var switching:Int?
    @State private var baseline:[Int:Int]?
    @State private var changes:[Int] = []
    @State private var comparing = false
    @State private var recording = false
    @State private var editing:Int?
    @State private var label = ""
    @State private var a = ""
    @State private var b = ""
    @AppStorage("EW270Q-saved-controls") private var stored = Data()
    @AppStorage("EW270Q-preset-names") private var aliases = Data()
    private var saved:[LearnedPair] { (try? JSONDecoder().decode([LearnedPair].self,from:stored)) ?? [] }
    private var names:[String:String] { (try? JSONDecoder().decode([String:String].self,from:aliases)) ?? [:] }
    private var page:MonitorPage { MonitorPage.all[tab] }
    private var available:Bool { link.report?.panels.contains(where:{$0.id == panel.id && $0.active && $0.name == panel.name}) == true }
    func request(_ code:Int?=nil,_ value:Int?=nil) {
        guard pending == nil, available else {return}
        let token = UUID()
        pending = token
        problem = nil
        link.perform(.init(action:code == nil ? .menu:.adjust,id:panel.id,level:value,group:tab,code:code,issued:token))
        DispatchQueue.main.asyncAfter(deadline:.now()+14) {
            if pending == token {pending = nil; comparing = false; recording = false; problem = "No reply. Refresh to try again."}
        }
    }
    func receive() {
        guard let token = pending, token == link.completed else {return}
        pending = nil
        problem = link.menuProblem
        guard let result = link.lastMenu, result.issued == token, result.display == panel.id, result.group == tab else { comparing = false; recording = false; return }
        reply = result
        if recording {
            recording = false
            if !result.values.isEmpty { baseline = result.values }
        } else if comparing {
            comparing = false
            if let baseline {
                changes = page.items.compactMap { item in
                    guard let before = baseline[item.id], let after = result.values[item.id],
                          before != after, item.accepts(before), item.accepts(after) else {return nil}
                    return item.id
                }
                if changes.isEmpty {problem = "No supported change detected. This option may only work on the monitor."}
            }
        }
    }
    var body:some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:0) {
                Group {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:3),spacing:8) {
                        ForEach(MonitorPage.all) { group in
                            Button {
                                guard tab != group.id else {return}
                                tab = group.id
                                reply = nil
                                baseline = nil
                                changes = []
                                request()
                            } label:{
                                Label(group.title,systemImage:group.icon).font(.subheadline.bold())
                                    .lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth:.infinity,minHeight:44)
                                    .background(tab == group.id ? amber:tile,in:RoundedRectangle(cornerRadius:14))
                                    .foregroundStyle(tab == group.id ? night:.white)
                            }
                        }
                    }.padding(.horizontal,18)
                }.disabled(pending != nil).padding(.vertical,12)
                ScrollView {
                    VStack(alignment:.leading,spacing:14) {
                        if !available {
                            Label("Reconnect the BenQ to the Mac, then reopen this menu.",systemImage:"cable.connector.slash")
                                .padding().frame(maxWidth:.infinity,alignment:.leading).background(tile,in:RoundedRectangle(cornerRadius:18))
                        } else {
                            if let problem { Text(problem).font(.callout).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true) }
                            if tab == 4 { learn }
                            else if let reply {
                                ForEach(page.items) { item in control(item,reply) }
                                Text("Dimmer reads settings from the monitor. If a control is unavailable, check the current color mode or input, then refresh.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            } else if pending != nil {
                                ProgressView("Reading monitor…").padding(.top,80).frame(maxWidth:.infinity)
                            }
                        }
                    }.disabled(pending != nil).padding(.horizontal,18).padding(.bottom,30)
                }
            }.background(night.ignoresSafeArea()).navigationTitle(panel.name).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.topBarLeading) {Button("Done") {dismiss()}}
                    ToolbarItem(placement:.topBarTrailing) {
                        if pending != nil {ProgressView()}
                        else {Button("Refresh",systemImage:"arrow.clockwise") { request() }.disabled(!available)}
                    }
                }
        }.tint(amber).onAppear {request()}
            .onChange(of:link.completed) { _,_ in receive() }
            .confirmationDialog("Switch video input?",isPresented:Binding(get:{switching != nil},set:{if !$0{switching=nil}}),titleVisibility:.visible,presenting:switching) { v in
                Button("Switch input") { request(0x60,v) }
            } message:{ _ in Text("You may lose the Mac picture and remote controls. Use the BenQ joystick to return to the Mac input.") }
            .alert(tab == 4 ? "Save control":"Name current preset",isPresented:Binding(get:{editing != nil},set:{ if !$0 {editing=nil} }),presenting:editing) { code in
                TextField("Name",text:$label)
                if tab == 4 {
                    TextField("First position",text:$a)
                    TextField("Second position",text:$b)
                }
                Button("Save") { save(code) }.disabled(label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button("Cancel",role:.cancel) {}
            }
    }
    private func save(_ code:Int) {
        guard let now = reply?.values[code] else {return}
        if tab == 4, let was = baseline?[code] {
            let pair = LearnedPair(code:code,name:label,first:was,second:now,firstName:a.isEmpty ? "First":a,secondName:b.isEmpty ? "Second":b)
            stored = (try? JSONEncoder().encode(saved.filter{$0.name != label}+[pair])) ?? stored
            baseline = nil
            changes = []
        } else {
            var dict = names
            dict["\(code)-\(now)"] = label
            aliases = (try? JSONEncoder().encode(dict)) ?? aliases
        }
    }
    func name(_ item:MonitorItem,_ value:Int) -> String {
        names["\(item.id)-\(value)"] ?? item.name(value)
    }
    @ViewBuilder private func control(_ item:MonitorItem,_ r:MonitorReply) -> some View {
        VStack(alignment:.leading,spacing:11) {
            if let version = r.values[item.id], item.options.isEmpty, item.bounds == nil {
                HStack {
                    Text(item.title).font(.headline)
                    Spacer()
                    Text("\(version >> 8).\(version & 255)").foregroundStyle(.secondary)
                }
            } else if let v = r.values[item.id], item.accepts(v) {
                if let limits = item.bounds {
                    let maxValue = r.maxima[item.id] ?? 0
                    let top = maxValue > 0 ? min(maxValue,limits.upperBound) : limits.upperBound
                    if top > limits.lowerBound, v <= top {
                        Adjustment(item:item,current:v,bounds:limits.lowerBound...top) { request(item.id,$0) }
                            .id("\(r.issued?.uuidString ?? "")-\(item.id)")
                    } else { unavailable(item) }
                } else {
                    Text(item.title).font(.headline)
                    Menu {
                        ForEach(item.options.keys.sorted(),id:\.self) { n in
                            Button {
                                guard n != v else {return}
                                if item.id == 0x60 { switching = n } else {request(item.id,n)}
                            } label: {
                                if v == n {Label(name(item,n),systemImage:"checkmark")} else {Text(name(item,n))}
                            }
                        }
                    } label:{
                        HStack {Text(name(item,v));Spacer();Image(systemName:"chevron.up.chevron.down")}
                            .padding(.horizontal,14).frame(minHeight:46).background(amber.opacity(0.1),in:RoundedRectangle(cornerRadius:14))
                    }
                    if item.id == 0x94 || item.id == 0xdc || item.id == 0x72 {
                        Button("Name current preset") { label = name(item,v); editing = item.id }.font(.footnote)
                    }
                }
                if !item.hint.isEmpty {Text(item.hint).font(.footnote).foregroundStyle(.secondary)}
            } else {unavailable(item)}
        }.padding(17).background(tile,in:RoundedRectangle(cornerRadius:21))
    }
    private func unavailable(_ item:MonitorItem) -> some View {
        HStack {Text(item.title).font(.headline);Spacer();Text("Unavailable").font(.footnote)}.foregroundStyle(.secondary)
    }
    @ViewBuilder private var learn:some View {
        ForEach(saved) { pair in
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(pair.name).font(.headline)
                    Spacer()
                    Button("Remove",systemImage:"trash",role:.destructive) {
                        stored = (try? JSONEncoder().encode(saved.filter{$0.id != pair.id})) ?? stored
                    }.labelStyle(.iconOnly).frame(minHeight:44)
                }
                HStack {
                    position(pair.firstName,pair.code,pair.first)
                    position(pair.secondName,pair.code,pair.second)
                }.disabled(reply?.values[pair.code] == nil)
            }.padding().background(tile,in:RoundedRectangle(cornerRadius:20))
        }
        VStack(alignment:.leading,spacing:14) {
            Label("Learn a setting",systemImage:"slider.horizontal.3").font(.title3.bold())
            Text("Some BenQ settings have no name in the display signal. Save two positions by changing one option on the monitor.")
            Text("1. Set the first position with the monitor joystick. Tap Record first position.\n\n2. Change just that setting. Tap Compare and give both positions a name.")
                .font(.callout).foregroundStyle(.secondary)
            Button(baseline == nil ? "Record first position":"Compare") {
                if baseline == nil {
                    recording = true
                    request()
                } else {comparing = true;request()}
            }.buttonStyle(Primary()).disabled(reply?.values.isEmpty != false)
            if baseline != nil { Button("Start over") { baseline = nil; changes = [];request() } }
            ForEach(changes,id:\.self) { code in
                if let original = baseline?[code], let now = reply?.values[code] {
                    Button(String(format:"Save control %02X  ·  %d → %d",code,original,now)) {
                        label = "";a = "";b = ""; editing = code
                    }.frame(minHeight:44)
                }
            }
        }.padding().background(tile,in:RoundedRectangle(cornerRadius:20))
        Text("Only settings that report a supported change can be learned. Use the joystick for locked or undetected settings.")
            .font(.footnote).foregroundStyle(.secondary)
    }
    private func position(_ title:String,_ code:Int,_ value:Int) -> some View {
        Button(title) {request(code,value)}.buttonStyle(.bordered)
            .tint(reply?.values[code] == value ? amber:.secondary).frame(minHeight:44)
    }
}

private struct Adjustment:View {
    let item:MonitorItem
    let current:Int
    let bounds:ClosedRange<Int>
    let apply:(Int)->Void
    @State private var draft:Double?
    @State private var commit:Task<Void,Never>?
    var body:some View {
        let n = Int(draft ?? Double(current))
        VStack(spacing:8) {
            HStack {
                Text(item.title).font(.headline)
                Spacer()
                Text("\(n) / \(bounds.upperBound)").monospacedDigit().foregroundStyle(amber)
            }
            HStack(spacing:10) {
                Button("Decrease",systemImage:"minus") { apply(n-1) }.disabled(n<=bounds.lowerBound).frame(width:38,height:44)
                Slider(value:Binding(get:{Double(n)},set:{ v in
                    draft = v
                    commit?.cancel()
                    commit = Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(400))
                        if !Task.isCancelled && Int(v) != current {apply(Int(v))}
                    }
                }),in:Double(bounds.lowerBound)...Double(bounds.upperBound),step:1)
                .accessibilityLabel(item.title)
                Button("Increase",systemImage:"plus") { apply(n+1) }.disabled(n>=bounds.upperBound).frame(width:38,height:44)
            }.labelStyle(.iconOnly)
        }.onDisappear {commit?.cancel()}
    }
}
